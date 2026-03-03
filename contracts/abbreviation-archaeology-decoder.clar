;; title: abbreviation-archaeology-decoder
;; version: 1.0.0
;; summary: Attempts to reverse-engineer what cryptic abbreviations meant to authors in legacy code
;; description: This contract decodes mysterious variable abbreviations like 'mgr2' from 2003,
;;              building a knowledge base of historical naming conventions and their meanings.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-confidence (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-invalid-vote (err u205))

;; Confidence level thresholds
(define-constant low-confidence-threshold u30)
(define-constant medium-confidence-threshold u60)
(define-constant high-confidence-threshold u85)

;; Maximum decodings per abbreviation
(define-constant max-decodings-per-abbr u10)

;; data vars
(define-data-var total-abbreviations-submitted uint u0)
(define-data-var total-decodings-attempted uint u0)
(define-data-var total-successful-decodings uint u0)
(define-data-var contract-active bool true)

;; data maps
;; Store abbreviation records with context
(define-map abbreviation-records
  { abbr-key: (string-ascii 64) }
  {
    submitter: principal,
    original-context: (string-ascii 256),
    year-discovered: uint,
    codebase-info: (string-ascii 128),
    submitted-at: uint,
    decoding-count: uint,
    is-resolved: bool
  }
)

;; Store decoding attempts for each abbreviation
(define-map decoding-attempts
  { abbr-key: (string-ascii 64), attempt-id: uint }
  {
    decoder: principal,
    proposed-meaning: (string-ascii 256),
    confidence-score: uint,
    reasoning: (string-ascii 512),
    upvotes: uint,
    downvotes: uint,
    submitted-at: uint,
    is-accepted: bool
  }
)

;; Track user voting on decoding attempts
(define-map user-votes
  { voter: principal, abbr-key: (string-ascii 64), attempt-id: uint }
  { vote-type: bool }  ;; true = upvote, false = downvote
)

;; Store decoder reputation scores
(define-map decoder-reputation
  { decoder: principal }
  {
    total-decodings: uint,
    accepted-decodings: uint,
    total-votes-received: uint,
    reputation-score: uint
  }
)

;; Track common abbreviation patterns and their typical meanings
(define-map pattern-library
  { pattern: (string-ascii 32) }
  {
    common-meaning: (string-ascii 128),
    occurrence-count: uint,
    confidence-level: uint,
    last-updated: uint
  }
)

;; Store historical context by decade
(define-map era-context
  { decade: uint }
  {
    common-patterns: (string-ascii 256),
    naming-conventions: (string-ascii 256),
    total-abbreviations: uint
  }
)

;; public functions

;; Submit a mysterious abbreviation for decoding
(define-public (submit-abbreviation 
  (abbr-key (string-ascii 64)) 
  (original-context (string-ascii 256))
  (year-discovered uint)
  (codebase-info (string-ascii 128)))
  (begin
    (asserts! (var-get contract-active) (err u206))
    (asserts! (is-none (map-get? abbreviation-records { abbr-key: abbr-key })) err-already-exists)
    
    ;; Store abbreviation record
    (map-set abbreviation-records
      { abbr-key: abbr-key }
      {
        submitter: tx-sender,
        original-context: original-context,
        year-discovered: year-discovered,
        codebase-info: codebase-info,
        submitted-at: stacks-block-height,
        decoding-count: u0,
        is-resolved: false
      }
    )
    
    ;; Increment total abbreviations
    (var-set total-abbreviations-submitted (+ (var-get total-abbreviations-submitted) u1))
    
    ;; Update era context
    (update-era-statistics year-discovered)
    
    (ok true)
  )
)

;; Submit a decoding attempt for an abbreviation
(define-public (decode-abbreviation
  (abbr-key (string-ascii 64))
  (proposed-meaning (string-ascii 256))
  (confidence-score uint)
  (reasoning (string-ascii 512)))
  (let
    (
      (abbr-record (unwrap! (map-get? abbreviation-records { abbr-key: abbr-key }) err-not-found))
      (current-count (get decoding-count abbr-record))
      (next-attempt-id (+ current-count u1))
    )
    (asserts! (var-get contract-active) (err u206))
    (asserts! (<= confidence-score u100) err-invalid-confidence)
    (asserts! (< current-count max-decodings-per-abbr) (err u207))
    
    ;; Store the decoding attempt
    (map-set decoding-attempts
      { abbr-key: abbr-key, attempt-id: next-attempt-id }
      {
        decoder: tx-sender,
        proposed-meaning: proposed-meaning,
        confidence-score: confidence-score,
        reasoning: reasoning,
        upvotes: u0,
        downvotes: u0,
        submitted-at: stacks-block-height,
        is-accepted: false
      }
    )
    
    ;; Update abbreviation record
    (map-set abbreviation-records
      { abbr-key: abbr-key }
      (merge abbr-record { decoding-count: next-attempt-id })
    )
    
    ;; Update decoder reputation
    (update-decoder-stats tx-sender)
    
    ;; Increment total decodings
    (var-set total-decodings-attempted (+ (var-get total-decodings-attempted) u1))
    
    (ok next-attempt-id)
  )
)

;; Vote on a decoding attempt
(define-public (vote-on-decoding (abbr-key (string-ascii 64)) (attempt-id uint) (is-upvote bool))
  (let
    (
      (attempt-data (unwrap! (map-get? decoding-attempts { abbr-key: abbr-key, attempt-id: attempt-id }) err-not-found))
      (existing-vote (map-get? user-votes { voter: tx-sender, abbr-key: abbr-key, attempt-id: attempt-id }))
    )
    (asserts! (var-get contract-active) (err u206))
    (asserts! (is-none existing-vote) err-invalid-vote)
    (asserts! (not (is-eq tx-sender (get decoder attempt-data))) (err u208))
    
    ;; Record the vote
    (map-set user-votes
      { voter: tx-sender, abbr-key: abbr-key, attempt-id: attempt-id }
      { vote-type: is-upvote }
    )
    
    ;; Update vote counts
    (if is-upvote
      (map-set decoding-attempts
        { abbr-key: abbr-key, attempt-id: attempt-id }
        (merge attempt-data { upvotes: (+ (get upvotes attempt-data) u1) })
      )
      (map-set decoding-attempts
        { abbr-key: abbr-key, attempt-id: attempt-id }
        (merge attempt-data { downvotes: (+ (get downvotes attempt-data) u1) })
      )
    )
    
    ;; Update decoder reputation with vote
    (update-decoder-votes (get decoder attempt-data) is-upvote)
    
    (ok true)
  )
)

;; Mark a decoding as accepted (by original submitter)
(define-public (accept-decoding (abbr-key (string-ascii 64)) (attempt-id uint))
  (let
    (
      (abbr-record (unwrap! (map-get? abbreviation-records { abbr-key: abbr-key }) err-not-found))
      (attempt-data (unwrap! (map-get? decoding-attempts { abbr-key: abbr-key, attempt-id: attempt-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get submitter abbr-record)) err-unauthorized)
    (asserts! (not (get is-resolved abbr-record)) (err u209))
    
    ;; Mark attempt as accepted
    (map-set decoding-attempts
      { abbr-key: abbr-key, attempt-id: attempt-id }
      (merge attempt-data { is-accepted: true })
    )
    
    ;; Mark abbreviation as resolved
    (map-set abbreviation-records
      { abbr-key: abbr-key }
      (merge abbr-record { is-resolved: true })
    )
    
    ;; Update successful decodings counter
    (var-set total-successful-decodings (+ (var-get total-successful-decodings) u1))
    
    ;; Update decoder's accepted count
    (increment-accepted-decodings (get decoder attempt-data))
    
    (ok true)
  )
)

;; Submit a common pattern to the library
(define-public (add-pattern (pattern (string-ascii 32)) (common-meaning (string-ascii 128)) (confidence-level uint))
  (begin
    (asserts! (var-get contract-active) (err u206))
    (asserts! (<= confidence-level u100) err-invalid-confidence)
    
    (map-set pattern-library
      { pattern: pattern }
      {
        common-meaning: common-meaning,
        occurrence-count: u1,
        confidence-level: confidence-level,
        last-updated: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Admin: Set contract active status
(define-public (set-contract-active (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-active active)
    (ok true)
  )
)

;; read only functions

;; Get abbreviation record
(define-read-only (get-abbreviation (abbr-key (string-ascii 64)))
  (ok (unwrap! (map-get? abbreviation-records { abbr-key: abbr-key }) err-not-found))
)

;; Get specific decoding attempt
(define-read-only (get-decoding-attempt (abbr-key (string-ascii 64)) (attempt-id uint))
  (ok (unwrap! (map-get? decoding-attempts { abbr-key: abbr-key, attempt-id: attempt-id }) err-not-found))
)

;; Get decoder reputation
(define-read-only (get-decoder-reputation (decoder principal))
  (ok (default-to
    { total-decodings: u0, accepted-decodings: u0, total-votes-received: u0, reputation-score: u0 }
    (map-get? decoder-reputation { decoder: decoder })
  ))
)

;; Get pattern from library
(define-read-only (get-pattern-info (pattern (string-ascii 32)))
  (ok (map-get? pattern-library { pattern: pattern }))
)

;; Get contract statistics
(define-read-only (get-contract-statistics)
  (ok {
    total-abbreviations: (var-get total-abbreviations-submitted),
    total-decodings: (var-get total-decodings-attempted),
    successful-decodings: (var-get total-successful-decodings),
    is-active: (var-get contract-active)
  })
)

;; Get confidence classification
(define-read-only (classify-confidence (score uint))
  (ok
    (if (< score low-confidence-threshold)
      "wild-guess"
      (if (< score medium-confidence-threshold)
        "educated-guess"
        (if (< score high-confidence-threshold)
          "likely-correct"
          "highly-confident"
        )
      )
    )
  )
)

;; Get user's vote on a specific attempt
(define-read-only (get-user-vote (voter principal) (abbr-key (string-ascii 64)) (attempt-id uint))
  (ok (map-get? user-votes { voter: voter, abbr-key: abbr-key, attempt-id: attempt-id }))
)

;; private functions

;; Update decoder statistics
(define-private (update-decoder-stats (decoder principal))
  (let
    (
      (current-stats (default-to
        { total-decodings: u0, accepted-decodings: u0, total-votes-received: u0, reputation-score: u0 }
        (map-get? decoder-reputation { decoder: decoder })
      ))
    )
    (map-set decoder-reputation
      { decoder: decoder }
      (merge current-stats {
        total-decodings: (+ (get total-decodings current-stats) u1),
        reputation-score: (+ (get reputation-score current-stats) u5)
      })
    )
  )
)

;; Update decoder reputation based on votes
(define-private (update-decoder-votes (decoder principal) (is-upvote bool))
  (let
    (
      (current-stats (unwrap-panic (map-get? decoder-reputation { decoder: decoder })))
    )
    (map-set decoder-reputation
      { decoder: decoder }
      (merge current-stats {
        total-votes-received: (+ (get total-votes-received current-stats) u1),
        reputation-score: (if is-upvote 
          (+ (get reputation-score current-stats) u10)
          (if (> (get reputation-score current-stats) u5)
            (- (get reputation-score current-stats) u5)
            u0
          )
        )
      })
    )
  )
)

;; Increment accepted decodings count
(define-private (increment-accepted-decodings (decoder principal))
  (let
    (
      (current-stats (unwrap-panic (map-get? decoder-reputation { decoder: decoder })))
    )
    (map-set decoder-reputation
      { decoder: decoder }
      (merge current-stats {
        accepted-decodings: (+ (get accepted-decodings current-stats) u1),
        reputation-score: (+ (get reputation-score current-stats) u100)
      })
    )
  )
)

;; Update era statistics
(define-private (update-era-statistics (year uint))
  (let
    (
      (decade (/ year u10))
      (current-era (default-to
        { common-patterns: "", naming-conventions: "", total-abbreviations: u0 }
        (map-get? era-context { decade: decade })
      ))
    )
    (map-set era-context
      { decade: decade }
      (merge current-era {
        total-abbreviations: (+ (get total-abbreviations current-era) u1)
      })
    )
  )
)

