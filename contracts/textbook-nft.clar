;; BookNet Textbook NFT Contract
;; Manages tokenized textbooks as NFTs with metadata and ownership

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u1000))
(define-constant ERR-TOKEN-NOT-FOUND (err u1001))
(define-constant ERR-ALREADY-EXISTS (err u1002))
(define-constant ERR-INVALID-ROYALTY (err u1003))
(define-constant ERR-INVALID-PRICE (err u1004))
(define-constant ERR-NOT-OWNER (err u1005))
(define-constant ERR-INVALID-RECIPIENT (err u1006))
(define-constant ERR-INSUFFICIENT-BALANCE (err u1007))
(define-constant ERR-INVALID-METADATA (err u1008))
(define-constant ERR-CONTRACT-PAUSED (err u1009))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-ROYALTY u2000) ;; 20% max royalty
(define-constant PLATFORM-FEE u300)  ;; 3% platform fee

;; NFT Definition
(define-non-fungible-token textbook-nft uint)

;; Data variables
(define-data-var next-token-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var total-supply uint u0)
(define-data-var platform-treasury uint u0)

;; Token metadata structure
(define-map token-metadata
  { token-id: uint }
  {
    title: (string-ascii 256),
    author: (string-ascii 128),
    publisher: (string-ascii 128),
    isbn: (string-ascii 20),
    subject: (string-ascii 64),
    edition: uint,
    publication-year: uint,
    content-hash: (string-ascii 64), ;; IPFS hash
    file-format: (string-ascii 16),  ;; PDF, EPUB, etc
    page-count: uint,
    language: (string-ascii 32),
    price: uint,
    royalty-rate: uint, ;; Basis points (100 = 1%)
    created-at: uint
  }
)

;; Author/Publisher information
(define-map content-creators
  { creator: principal }
  {
    name: (string-ascii 128),
    verified: bool,
    total-books: uint,
    total-earnings: uint,
    reputation-score: uint
  }
)

;; Token ownership tracking
(define-map token-owners
  { token-id: uint }
  {
    owner: principal,
    purchase-price: uint,
    purchase-date: uint,
    access-type: (string-ascii 16), ;; "permanent", "rental", "subscription"
    expiry-date: (optional uint)
  }
)

;; Textbook editions tracking
(define-map textbook-editions
  { isbn: (string-ascii 20), edition: uint }
  { token-id: uint, active: bool }
)

;; Subject categories
(define-map subject-stats
  { subject: (string-ascii 64) }
  { total-books: uint, total-sales: uint }
)

;; Helper functions

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (calculate-platform-fee (price uint))
  (/ (* price PLATFORM-FEE) u10000)
)

(define-private (calculate-royalty (price uint) (royalty-rate uint))
  (/ (* price royalty-rate) u10000)
)

(define-private (validate-royalty-rate (rate uint))
  (<= rate MAX-ROYALTY)
)

;; Administrative functions

(define-public (pause-contract (paused bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (var-set contract-paused paused))
  )
)

(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee u1000) ERR-INVALID-PRICE) ;; Max 10% platform fee
    ;; This would require a contract upgrade in real implementation
    (ok true)
  )
)

;; Content creator management

(define-public (register-creator (name (string-ascii 128)))
  (let (
    (existing-creator (map-get? content-creators { creator: tx-sender }))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (is-none existing-creator) ERR-ALREADY-EXISTS)
    
    (map-set content-creators
      { creator: tx-sender }
      {
        name: name,
        verified: false,
        total-books: u0,
        total-earnings: u0,
        reputation-score: u100 ;; Starting reputation
      }
    )
    (ok true)
  )
)

(define-public (verify-creator (creator principal))
  (let (
    (creator-data (unwrap! (map-get? content-creators { creator: creator }) ERR-NOT-AUTHORIZED))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set content-creators
      { creator: creator }
      (merge creator-data { verified: true })
    )
    (ok true)
  )
)

;; NFT minting functions

(define-public (mint-textbook 
  (title (string-ascii 256))
  (author (string-ascii 128))
  (publisher (string-ascii 128))
  (isbn (string-ascii 20))
  (subject (string-ascii 64))
  (edition uint)
  (publication-year uint)
  (content-hash (string-ascii 64))
  (file-format (string-ascii 16))
  (page-count uint)
  (language (string-ascii 32))
  (price uint)
  (royalty-rate uint)
  )
  (let (
    (token-id (var-get next-token-id))
    (creator-data (map-get? content-creators { creator: tx-sender }))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (> price u0) ERR-INVALID-PRICE)
    (asserts! (validate-royalty-rate royalty-rate) ERR-INVALID-ROYALTY)
    (asserts! (> (len title) u0) ERR-INVALID-METADATA)
    (asserts! (> (len content-hash) u0) ERR-INVALID-METADATA)
    (asserts! (is-some creator-data) ERR-NOT-AUTHORIZED)
    
    ;; Check if this edition already exists
    (asserts! (is-none (map-get? textbook-editions { isbn: isbn, edition: edition })) ERR-ALREADY-EXISTS)
    
    ;; Mint the NFT to the creator
    (try! (nft-mint? textbook-nft token-id tx-sender))
    
    ;; Store metadata
    (map-set token-metadata
      { token-id: token-id }
      {
        title: title,
        author: author,
        publisher: publisher,
        isbn: isbn,
        subject: subject,
        edition: edition,
        publication-year: publication-year,
        content-hash: content-hash,
        file-format: file-format,
        page-count: page-count,
        language: language,
        price: price,
        royalty-rate: royalty-rate,
        created-at: stacks-block-height
      }
    )
    
    ;; Store ownership info
    (map-set token-owners
      { token-id: token-id }
      {
        owner: tx-sender,
        purchase-price: price,
        purchase-date: stacks-block-height,
        access-type: "permanent",
        expiry-date: none
      }
    )
    
    ;; Track edition
    (map-set textbook-editions
      { isbn: isbn, edition: edition }
      { token-id: token-id, active: true }
    )
    
    ;; Update subject stats
    (let (
      (current-stats (default-to { total-books: u0, total-sales: u0 } 
                                 (map-get? subject-stats { subject: subject })))
    )
      (map-set subject-stats
        { subject: subject }
        (merge current-stats { total-books: (+ (get total-books current-stats) u1) })
      )
    )
    
    ;; Update creator stats
    (match creator-data
      creator-info
      (map-set content-creators
        { creator: tx-sender }
        (merge creator-info { total-books: (+ (get total-books creator-info) u1) })
      )
      false ;; This shouldn't happen due to earlier check
    )
    
    ;; Update contract state
    (var-set next-token-id (+ token-id u1))
    (var-set total-supply (+ (var-get total-supply) u1))
    
    (ok token-id)
  )
)

;; NFT transfer functions

(define-public (transfer (token-id uint) (sender principal) (recipient principal))
  (let (
    (token-owner (unwrap! (nft-get-owner? textbook-nft token-id) ERR-TOKEN-NOT-FOUND))
    (ownership-data (unwrap! (map-get? token-owners { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (is-eq sender token-owner) ERR-NOT-OWNER)
    (asserts! (or (is-eq tx-sender sender) (is-eq tx-sender (get owner ownership-data))) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq recipient sender)) ERR-INVALID-RECIPIENT)
    
    ;; Transfer the NFT
    (try! (nft-transfer? textbook-nft token-id sender recipient))
    
    ;; Update ownership data
    (map-set token-owners
      { token-id: token-id }
      (merge ownership-data {
        owner: recipient,
        purchase-date: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Burn function for expired rentals or damaged content

(define-public (burn-token (token-id uint))
  (let (
    (token-owner (unwrap! (nft-get-owner? textbook-nft token-id) ERR-TOKEN-NOT-FOUND))
  )
    (asserts! (or (is-contract-owner) (is-eq tx-sender token-owner)) ERR-NOT-AUTHORIZED)
    
    ;; Burn the NFT
    (try! (nft-burn? textbook-nft token-id token-owner))
    
    ;; Clean up maps
    (map-delete token-metadata { token-id: token-id })
    (map-delete token-owners { token-id: token-id })
    
    ;; Update total supply
    (var-set total-supply (- (var-get total-supply) u1))
    
    (ok true)
  )
)

;; Metadata update functions (for corrections/updates)

(define-public (update-metadata 
  (token-id uint)
  (title (string-ascii 256))
  (price uint)
  )
  (let (
    (token-owner (unwrap! (nft-get-owner? textbook-nft token-id) ERR-TOKEN-NOT-FOUND))
    (current-metadata (unwrap! (map-get? token-metadata { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender token-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> price u0) ERR-INVALID-PRICE)
    (asserts! (> (len title) u0) ERR-INVALID-METADATA)
    
    (map-set token-metadata
      { token-id: token-id }
      (merge current-metadata {
        title: title,
        price: price
      })
    )
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-last-token-id)
  (- (var-get next-token-id) u1)
)

(define-read-only (get-total-supply)
  (var-get total-supply)
)

(define-read-only (get-token-uri (token-id uint))
  (match (map-get? token-metadata { token-id: token-id })
    metadata (some (get content-hash metadata))
    none
  )
)

(define-read-only (get-owner (token-id uint))
  (ok (nft-get-owner? textbook-nft token-id))
)

(define-read-only (get-token-metadata (token-id uint))
  (map-get? token-metadata { token-id: token-id })
)

(define-read-only (get-token-ownership (token-id uint))
  (map-get? token-owners { token-id: token-id })
)

(define-read-only (get-creator-info (creator principal))
  (map-get? content-creators { creator: creator })
)

(define-read-only (get-edition-token (isbn (string-ascii 20)) (edition uint))
  (map-get? textbook-editions { isbn: isbn, edition: edition })
)

(define-read-only (get-subject-stats (subject (string-ascii 64)))
  (map-get? subject-stats { subject: subject })
)

(define-read-only (is-token-owner (token-id uint) (user principal))
  (match (nft-get-owner? textbook-nft token-id)
    owner (is-eq owner user)
    false
  )
)

(define-read-only (calculate-fees (price uint) (royalty-rate uint))
  (let (
    (platform-fee (calculate-platform-fee price))
    (royalty (calculate-royalty price royalty-rate))
    (seller-amount (- price (+ platform-fee royalty)))
  )
    {
      platform-fee: platform-fee,
      royalty: royalty,
      seller-amount: seller-amount
    }
  )
)

(define-read-only (get-contract-info)
  {
    total-supply: (var-get total-supply),
    next-token-id: (var-get next-token-id),
    contract-paused: (var-get contract-paused),
    platform-treasury: (var-get platform-treasury)
  }
)

;; SIP-009 compliance functions

(define-read-only (get-token-uri-helper (token-id uint))
  (get-token-uri token-id)
)

(define-read-only (get-owner-helper (token-id uint))
  (get-owner token-id)
)

;; Emergency functions

(define-public (emergency-withdraw)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (var-get contract-paused) ERR-NOT-AUTHORIZED)
    
    (let (
      (treasury-balance (var-get platform-treasury))
    )
      (asserts! (> treasury-balance u0) ERR-INSUFFICIENT-BALANCE)
      
      (try! (stx-transfer? treasury-balance tx-sender CONTRACT-OWNER))
      (var-set platform-treasury u0)
      
      (ok treasury-balance)
    )
  )
)

;; title: textbook-nft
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

