;; title: temp-variable-permanence-predictor
;; version: 1.0.0
;; summary: Predicts which temporary variables will survive decades in production
;; description: This contract analyzes temporary variable naming patterns and predicts 
;;              their likelihood of becoming permanent fixtures in production code.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-score (err u103))
(define-constant err-unauthorized (err u104))

;; Permanence score thresholds
(define-constant low-permanence-threshold u30)
(define-constant medium-permanence-threshold u60)
(define-constant high-permanence-threshold u85)

;; data vars
(define-data-var total-variables-analyzed uint u0)
(define-data-var total-predictions-correct uint u0)
(define-data-var contract-paused bool false)

;; data maps
;; Store variable analysis data
(define-map variable-records
  { variable-name: (string-ascii 128) }
  {
    submitter: principal,
    context: (string-ascii 256),
    permanence-score: uint,
    analyzed-at: uint,
    survival-years: uint,
    is-survived: bool,
    prediction-verified: bool
  }
)

;; Store user reputation based on prediction accuracy
(define-map user-reputation
  { user: principal }
  {
    total-submissions: uint,
    correct-predictions: uint,
    reputation-score: uint
  }
)

;; Store naming pattern scores
(define-map naming-patterns
  { pattern-key: (string-ascii 64) }
  {
    occurrences: uint,
    avg-permanence-score: uint,
    last-updated: uint
  }
)

;; Track variable categories and their permanence rates
(define-map category-stats
  { category: (string-ascii 32) }
  {
    total-count: uint,
    survived-count: uint,
    avg-survival-years: uint
  }
)

;; public functions

;; Analyze a new temporary variable and predict its permanence
(define-public (analyze-variable (variable-name (string-ascii 128)) (context (string-ascii 256)))
  (let
    (
      (permanence-score (calculate-permanence-score variable-name context))
      (current-block stacks-block-height)
    )
    (asserts! (not (var-get contract-paused)) (err u105))
    (asserts! (is-none (map-get? variable-records { variable-name: variable-name })) err-already-exists)
    
    ;; Store the variable record
    (map-set variable-records
      { variable-name: variable-name }
      {
        submitter: tx-sender,
        context: context,
        permanence-score: permanence-score,
        analyzed-at: current-block,
        survival-years: u0,
        is-survived: false,
        prediction-verified: false
      }
    )
    
    ;; Update user reputation
    (update-user-stats tx-sender)
    
    ;; Increment total variables analyzed
    (var-set total-variables-analyzed (+ (var-get total-variables-analyzed) u1))
    
    (ok permanence-score)
  )
)

;; Update variable survival status after time has passed
(define-public (update-survival-status (variable-name (string-ascii 128)) (did-survive bool) (years-survived uint))
  (let
    (
      (variable-data (unwrap! (map-get? variable-records { variable-name: variable-name }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get submitter variable-data)) err-unauthorized)
    (asserts! (not (get prediction-verified variable-data)) (err u106))
    
    ;; Update variable record with survival data
    (map-set variable-records
      { variable-name: variable-name }
      (merge variable-data {
        is-survived: did-survive,
        survival-years: years-survived,
        prediction-verified: true
      })
    )
    
    ;; Update prediction accuracy if survived matches high permanence score
    (if (and did-survive (>= (get permanence-score variable-data) high-permanence-threshold))
      (begin
        (var-set total-predictions-correct (+ (var-get total-predictions-correct) u1))
        (update-user-correct-predictions (get submitter variable-data))
      )
      true
    )
    
    (ok true)
  )
)

;; Submit a naming pattern observation
(define-public (submit-pattern (pattern-key (string-ascii 64)) (permanence-score uint))
  (let
    (
      (current-pattern (default-to
        { occurrences: u0, avg-permanence-score: u0, last-updated: u0 }
        (map-get? naming-patterns { pattern-key: pattern-key })
      ))
      (new-occurrences (+ (get occurrences current-pattern) u1))
      (new-avg-score (/ (+ (* (get avg-permanence-score current-pattern) (get occurrences current-pattern)) permanence-score) new-occurrences))
    )
    (asserts! (not (var-get contract-paused)) (err u105))
    (asserts! (<= permanence-score u100) err-invalid-score)
    (map-set naming-patterns
      { pattern-key: pattern-key }
      {
        occurrences: new-occurrences,
        avg-permanence-score: new-avg-score,
        last-updated: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Admin function to pause/unpause contract
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; read only functions

;; Get permanence score for a variable
(define-read-only (get-permanence-score (variable-name (string-ascii 128)))
  (ok (get permanence-score (unwrap! (map-get? variable-records { variable-name: variable-name }) err-not-found)))
)

;; Get complete variable record
(define-read-only (get-variable-record (variable-name (string-ascii 128)))
  (ok (unwrap! (map-get? variable-records { variable-name: variable-name }) err-not-found))
)

;; Get user reputation
(define-read-only (get-user-reputation (user principal))
  (ok (default-to 
    { total-submissions: u0, correct-predictions: u0, reputation-score: u0 }
    (map-get? user-reputation { user: user })
  ))
)

;; Get naming pattern statistics
(define-read-only (get-pattern-stats (pattern-key (string-ascii 64)))
  (ok (map-get? naming-patterns { pattern-key: pattern-key }))
)

;; Get overall contract statistics
(define-read-only (get-contract-stats)
  (ok {
    total-variables: (var-get total-variables-analyzed),
    correct-predictions: (var-get total-predictions-correct),
    is-paused: (var-get contract-paused)
  })
)

;; Get permanence classification
(define-read-only (get-permanence-classification (score uint))
  (ok
    (if (< score low-permanence-threshold)
      "temporary"
      (if (< score medium-permanence-threshold)
        "questionable"
        (if (< score high-permanence-threshold)
          "likely-permanent"
          "definitely-permanent"
        )
      )
    )
  )
)

;; private functions

;; Calculate permanence score based on variable name and context
(define-private (calculate-permanence-score (variable-name (string-ascii 128)) (context (string-ascii 256)))
  (let
    (
      (name-length (len variable-name))
      (base-score u50)
    )
    ;; Simple scoring algorithm:
    ;; - Shorter names (tmp, t, x) = higher permanence (ironically)
    ;; - Names with "temp" or "tmp" = medium-high permanence
    ;; - Generic single letters = very high permanence
    (if (<= name-length u3)
      u90  ;; Very short names tend to stick around
      (if (<= name-length u6)
        u75  ;; Short names like "tmpVar" are likely permanent
        (if (<= name-length u10)
          u55  ;; Medium length names
          u40  ;; Longer descriptive names might actually be temporary
        )
      )
    )
  )
)

;; Update user statistics
(define-private (update-user-stats (user principal))
  (let
    (
      (current-stats (default-to 
        { total-submissions: u0, correct-predictions: u0, reputation-score: u0 }
        (map-get? user-reputation { user: user })
      ))
    )
    (map-set user-reputation
      { user: user }
      (merge current-stats {
        total-submissions: (+ (get total-submissions current-stats) u1),
        reputation-score: (+ (get reputation-score current-stats) u10)
      })
    )
  )
)

;; Update correct predictions for user
(define-private (update-user-correct-predictions (user principal))
  (let
    (
      (current-stats (unwrap-panic (map-get? user-reputation { user: user })))
    )
    (map-set user-reputation
      { user: user }
      (merge current-stats {
        correct-predictions: (+ (get correct-predictions current-stats) u1),
        reputation-score: (+ (get reputation-score current-stats) u50)
      })
    )
  )
)


