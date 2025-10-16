;; BookNet Marketplace Contract
;; Handles buying, selling, renting, and trading of textbook NFTs

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u2000))
(define-constant ERR-TOKEN-NOT-FOUND (err u2001))
(define-constant ERR-LISTING-NOT-FOUND (err u2002))
(define-constant ERR-INSUFFICIENT-FUNDS (err u2003))
(define-constant ERR-INVALID-PRICE (err u2004))
(define-constant ERR-NOT-OWNER (err u2005))
(define-constant ERR-ALREADY-LISTED (err u2006))
(define-constant ERR-INVALID-DURATION (err u2007))
(define-constant ERR-RENTAL-EXPIRED (err u2008))
(define-constant ERR-RENTAL-ACTIVE (err u2009))
(define-constant ERR-CONTRACT-PAUSED (err u2010))
(define-constant ERR-INVALID-AMOUNT (err u2011))
(define-constant ERR-SAME-USER (err u2012))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant PLATFORM-FEE u300)     ;; 3% platform fee
(define-constant MIN-RENTAL-DURATION u144) ;; 1 day minimum
(define-constant MAX-RENTAL-DURATION u52560) ;; ~1 year maximum
(define-constant ESCROW-TIMEOUT u1008)  ;; 7 days escrow timeout

;; Listing types
(define-constant LISTING-TYPE-SALE u1)
(define-constant LISTING-TYPE-RENTAL u2)
(define-constant LISTING-TYPE-AUCTION u3)

;; Data variables
(define-data-var next-listing-id uint u1)
(define-data-var next-rental-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var platform-treasury uint u0)
(define-data-var total-sales uint u0)
(define-data-var total-volume uint u0)

;; Sale listings
(define-map sale-listings
  { listing-id: uint }
  {
    token-id: uint,
    seller: principal,
    price: uint,
    listing-type: uint, ;; 1=sale, 2=rental, 3=auction
    created-at: uint,
    expires-at: uint,
    active: bool
  }
)

;; Rental listings and tracking
(define-map rental-listings
  { listing-id: uint }
  {
    token-id: uint,
    owner: principal,
    rental-price: uint, ;; Price per duration
    duration-blocks: uint,
    max-rentals: uint,
    current-rentals: uint,
    created-at: uint,
    active: bool
  }
)

(define-map active-rentals
  { rental-id: uint }
  {
    token-id: uint,
    owner: principal,
    renter: principal,
    rental-price: uint,
    start-block: uint,
    end-block: uint,
    returned: bool
  }
)

;; Auction system
(define-map auctions
  { listing-id: uint }
  {
    token-id: uint,
    seller: principal,
    starting-price: uint,
    current-bid: uint,
    highest-bidder: (optional principal),
    end-block: uint,
    ended: bool
  }
)

(define-map auction-bids
  { listing-id: uint, bidder: principal }
  { amount: uint, bid-time: uint }
)

;; Escrow for secure transactions
(define-map escrows
  { escrow-id: uint }
  {
    buyer: principal,
    seller: principal,
    amount: uint,
    token-id: uint,
    created-at: uint,
    expires-at: uint,
    completed: bool,
    disputed: bool
  }
)

;; User statistics
(define-map user-stats
  { user: principal }
  {
    books-purchased: uint,
    books-sold: uint,
    books-rented: uint,
    total-spent: uint,
    total-earned: uint,
    reputation: uint
  }
)

;; Helper functions

(define-private (calculate-platform-fee (price uint))
  (/ (* price PLATFORM-FEE) u10000)
)

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (update-user-stats (user principal) (spent uint) (earned uint) (action (string-ascii 16)))
  (let (
    (current-stats (default-to
      { books-purchased: u0, books-sold: u0, books-rented: u0, 
        total-spent: u0, total-earned: u0, reputation: u100 }
      (map-get? user-stats { user: user })
    ))
  )
    (map-set user-stats
      { user: user }
      (merge current-stats {
        books-purchased: (if (is-eq action "purchase") 
                        (+ (get books-purchased current-stats) u1)
                        (get books-purchased current-stats)),
        books-sold: (if (is-eq action "sale")
                   (+ (get books-sold current-stats) u1)
                   (get books-sold current-stats)),
        books-rented: (if (is-eq action "rental")
                     (+ (get books-rented current-stats) u1)
                     (get books-rented current-stats)),
        total-spent: (+ (get total-spent current-stats) spent),
        total-earned: (+ (get total-earned current-stats) earned),
        reputation: (+ (get reputation current-stats) u1) ;; Simple reputation increment
      })
    )
  )
)

;; Administrative functions

(define-public (pause-contract (paused bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (var-set contract-paused paused))
  )
)

;; Listing management

(define-public (list-for-sale (token-id uint) (price uint) (duration-blocks uint))
  (let (
    (listing-id (var-get next-listing-id))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (> price u0) ERR-INVALID-PRICE)
    (asserts! (> duration-blocks u0) ERR-INVALID-DURATION)
    
    ;; Check if already listed (simplified check)
    (asserts! (is-none (map-get? sale-listings { listing-id: listing-id })) ERR-ALREADY-LISTED)
    
    ;; Create listing
    (map-set sale-listings
      { listing-id: listing-id }
      {
        token-id: token-id,
        seller: tx-sender,
        price: price,
        listing-type: LISTING-TYPE-SALE,
        created-at: stacks-block-height,
        expires-at: (+ stacks-block-height duration-blocks),
        active: true
      }
    )
    
    (var-set next-listing-id (+ listing-id u1))
    (ok listing-id)
  )
)

(define-public (cancel-listing (listing-id uint))
  (let (
    (listing (unwrap! (map-get? sale-listings { listing-id: listing-id }) ERR-LISTING-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get seller listing)) ERR-NOT-AUTHORIZED)
    (asserts! (get active listing) ERR-LISTING-NOT-FOUND)
    
    (map-set sale-listings
      { listing-id: listing-id }
      (merge listing { active: false })
    )
    
    (ok true)
  )
)

;; Purchase functions

(define-public (purchase-textbook (listing-id uint))
  (let (
    (listing (unwrap! (map-get? sale-listings { listing-id: listing-id }) ERR-LISTING-NOT-FOUND))
    (price (get price listing))
    (seller (get seller listing))
    (platform-fee (calculate-platform-fee price))
    (seller-amount (- price platform-fee))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (get active listing) ERR-LISTING-NOT-FOUND)
    (asserts! (< stacks-block-height (get expires-at listing)) ERR-LISTING-NOT-FOUND)
    (asserts! (not (is-eq tx-sender seller)) ERR-SAME-USER)
    
    ;; Transfer payment
    (try! (stx-transfer? price tx-sender (as-contract tx-sender)))
    
    ;; Pay seller
    (try! (as-contract (stx-transfer? seller-amount tx-sender seller)))
    
    ;; Update platform treasury
    (var-set platform-treasury (+ (var-get platform-treasury) platform-fee))
    
    ;; Mark listing as inactive
    (map-set sale-listings
      { listing-id: listing-id }
      (merge listing { active: false })
    )
    
    ;; Update statistics
    (update-user-stats tx-sender price u0 "purchase")
    (update-user-stats seller u0 seller-amount "sale")
    (var-set total-sales (+ (var-get total-sales) u1))
    (var-set total-volume (+ (var-get total-volume) price))
    
    (ok true)
  )
)

;; Rental system

(define-public (list-for-rent 
  (token-id uint) 
  (rental-price uint) 
  (duration-blocks uint) 
  (max-rentals uint)
  )
  (let (
    (listing-id (var-get next-listing-id))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (> rental-price u0) ERR-INVALID-PRICE)
    (asserts! (and (>= duration-blocks MIN-RENTAL-DURATION) 
                  (<= duration-blocks MAX-RENTAL-DURATION)) ERR-INVALID-DURATION)
    (asserts! (> max-rentals u0) ERR-INVALID-AMOUNT)
    
    (map-set rental-listings
      { listing-id: listing-id }
      {
        token-id: token-id,
        owner: tx-sender,
        rental-price: rental-price,
        duration-blocks: duration-blocks,
        max-rentals: max-rentals,
        current-rentals: u0,
        created-at: stacks-block-height,
        active: true
      }
    )
    
    (var-set next-listing-id (+ listing-id u1))
    (ok listing-id)
  )
)

(define-public (rent-textbook (listing-id uint))
  (let (
    (rental-listing (unwrap! (map-get? rental-listings { listing-id: listing-id }) ERR-LISTING-NOT-FOUND))
    (rental-id (var-get next-rental-id))
    (rental-price (get rental-price rental-listing))
    (duration (get duration-blocks rental-listing))
    (owner (get owner rental-listing))
    (platform-fee (calculate-platform-fee rental-price))
    (owner-amount (- rental-price platform-fee))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (get active rental-listing) ERR-LISTING-NOT-FOUND)
    (asserts! (< (get current-rentals rental-listing) (get max-rentals rental-listing)) ERR-RENTAL-ACTIVE)
    (asserts! (not (is-eq tx-sender owner)) ERR-SAME-USER)
    
    ;; Transfer rental payment
    (try! (stx-transfer? rental-price tx-sender (as-contract tx-sender)))
    
    ;; Pay owner
    (try! (as-contract (stx-transfer? owner-amount tx-sender owner)))
    
    ;; Update platform treasury
    (var-set platform-treasury (+ (var-get platform-treasury) platform-fee))
    
    ;; Create rental record
    (map-set active-rentals
      { rental-id: rental-id }
      {
        token-id: (get token-id rental-listing),
        owner: owner,
        renter: tx-sender,
        rental-price: rental-price,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height duration),
        returned: false
      }
    )
    
    ;; Update rental listing
    (map-set rental-listings
      { listing-id: listing-id }
      (merge rental-listing {
        current-rentals: (+ (get current-rentals rental-listing) u1)
      })
    )
    
    ;; Update statistics
    (update-user-stats tx-sender rental-price u0 "rental")
    (update-user-stats owner u0 owner-amount "rental")
    
    (var-set next-rental-id (+ rental-id u1))
    (ok rental-id)
  )
)

(define-public (return-rental (rental-id uint))
  (let (
    (rental (unwrap! (map-get? active-rentals { rental-id: rental-id }) ERR-RENTAL-EXPIRED))
  )
    (asserts! (or (is-eq tx-sender (get renter rental)) 
                 (is-eq tx-sender (get owner rental))) ERR-NOT-AUTHORIZED)
    (asserts! (not (get returned rental)) ERR-RENTAL-EXPIRED)
    
    ;; Mark as returned
    (map-set active-rentals
      { rental-id: rental-id }
      (merge rental { returned: true })
    )
    
    (ok true)
  )
)

;; Auction system

(define-public (create-auction 
  (token-id uint) 
  (starting-price uint) 
  (duration-blocks uint)
  )
  (let (
    (listing-id (var-get next-listing-id))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (> starting-price u0) ERR-INVALID-PRICE)
    (asserts! (> duration-blocks u0) ERR-INVALID-DURATION)
    
    (map-set auctions
      { listing-id: listing-id }
      {
        token-id: token-id,
        seller: tx-sender,
        starting-price: starting-price,
        current-bid: starting-price,
        highest-bidder: none,
        end-block: (+ stacks-block-height duration-blocks),
        ended: false
      }
    )
    
    (var-set next-listing-id (+ listing-id u1))
    (ok listing-id)
  )
)

(define-public (place-bid (listing-id uint) (bid-amount uint))
  (let (
    (auction (unwrap! (map-get? auctions { listing-id: listing-id }) ERR-LISTING-NOT-FOUND))
    (current-bid (get current-bid auction))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (not (get ended auction)) ERR-LISTING-NOT-FOUND)
    (asserts! (< stacks-block-height (get end-block auction)) ERR-LISTING-NOT-FOUND)
    (asserts! (> bid-amount current-bid) ERR-INVALID-PRICE)
    (asserts! (not (is-eq tx-sender (get seller auction))) ERR-SAME-USER)
    
    ;; Return previous bid if exists
    (match (get highest-bidder auction)
      previous-bidder
      (try! (as-contract (stx-transfer? current-bid tx-sender previous-bidder)))
      true
    )
    
    ;; Take new bid into escrow
    (try! (stx-transfer? bid-amount tx-sender (as-contract tx-sender)))
    
    ;; Update auction
    (map-set auctions
      { listing-id: listing-id }
      (merge auction {
        current-bid: bid-amount,
        highest-bidder: (some tx-sender)
      })
    )
    
    ;; Record bid
    (map-set auction-bids
      { listing-id: listing-id, bidder: tx-sender }
      { amount: bid-amount, bid-time: stacks-block-height }
    )
    
    (ok true)
  )
)

(define-public (end-auction (listing-id uint))
  (let (
    (auction (unwrap! (map-get? auctions { listing-id: listing-id }) ERR-LISTING-NOT-FOUND))
    (final-bid (get current-bid auction))
    (seller (get seller auction))
    (platform-fee (calculate-platform-fee final-bid))
    (seller-amount (- final-bid platform-fee))
  )
    (asserts! (not (get ended auction)) ERR-LISTING-NOT-FOUND)
    (asserts! (>= stacks-block-height (get end-block auction)) ERR-INVALID-DURATION)
    
    ;; Pay seller if there was a winning bid
    (match (get highest-bidder auction)
      winner
      (begin
        (try! (as-contract (stx-transfer? seller-amount tx-sender seller)))
        (var-set platform-treasury (+ (var-get platform-treasury) platform-fee))
        (update-user-stats winner final-bid u0 "purchase")
        (update-user-stats seller u0 seller-amount "sale")
      )
      ;; No bids, auction failed
      true
    )
    
    ;; Mark auction as ended
    (map-set auctions
      { listing-id: listing-id }
      (merge auction { ended: true })
    )
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-listing (listing-id uint))
  (map-get? sale-listings { listing-id: listing-id })
)

(define-read-only (get-rental-listing (listing-id uint))
  (map-get? rental-listings { listing-id: listing-id })
)

(define-read-only (get-rental (rental-id uint))
  (map-get? active-rentals { rental-id: rental-id })
)

(define-read-only (get-auction (listing-id uint))
  (map-get? auctions { listing-id: listing-id })
)

(define-read-only (get-user-stats (user principal))
  (map-get? user-stats { user: user })
)

(define-read-only (get-marketplace-stats)
  {
    total-sales: (var-get total-sales),
    total-volume: (var-get total-volume),
    platform-treasury: (var-get platform-treasury),
    next-listing-id: (var-get next-listing-id),
    contract-paused: (var-get contract-paused)
  }
)

(define-read-only (calculate-rental-cost (price uint) (duration uint))
  {
    total-cost: price,
    platform-fee: (calculate-platform-fee price),
    owner-earnings: (- price (calculate-platform-fee price))
  }
)

(define-read-only (is-rental-active (rental-id uint))
  (match (map-get? active-rentals { rental-id: rental-id })
    rental (and (not (get returned rental)) 
               (< stacks-block-height (get end-block rental)))
    false
  )
)

;; Emergency functions

(define-public (emergency-withdraw)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (var-get contract-paused) ERR-NOT-AUTHORIZED)
    
    (let (
      (treasury-balance (var-get platform-treasury))
    )
      (asserts! (> treasury-balance u0) ERR-INSUFFICIENT-FUNDS)
      
      (try! (as-contract (stx-transfer? treasury-balance tx-sender CONTRACT-OWNER)))
      (var-set platform-treasury u0)
      
      (ok treasury-balance)
    )
  )
)

;; title: marketplace
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

