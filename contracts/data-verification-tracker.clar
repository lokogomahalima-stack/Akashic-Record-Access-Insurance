;; Data Verification Tracker Contract
;; Universal record authenticity and temporal accuracy verification

;; Define error constants
(define-constant ERR-UNAUTHORIZED u300)
(define-constant ERR-INVALID-RECORD-ID u301)
(define-constant ERR-RECORD-NOT-EXISTS u302)
(define-constant ERR-VERIFICATION-FAILED u303)
(define-constant ERR-TEMPORAL-INCONSISTENCY u304)
(define-constant ERR-INVALID-VERIFICATION-SCORE u305)
(define-constant ERR-INSUFFICIENT-VERIFICATION-POWER u306)
(define-constant ERR-RECORD-LOCKED u307)
(define-constant ERR-VERIFICATION-EXPIRED u308)

;; Define contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Define verification thresholds
(define-constant MIN-VERIFICATION-SCORE u85)
(define-constant TEMPORAL-WINDOW-BLOCKS u144) ;; ~24 hours in blocks
(define-constant VERIFICATION-VALIDITY-BLOCKS u1008) ;; ~1 week in blocks
(define-constant MAX-VERIFICATION-ATTEMPTS u3)

;; Define data variables
(define-data-var verification-system-active bool true)
(define-data-var total-records-tracked uint u0)
(define-data-var total-verifications-performed uint u0)
(define-data-var global-authenticity-threshold uint u90)

;; Define record data structure
(define-map record-data
  { record-id: uint }
  {
    data-hash: (buff 32),
    creator: principal,
    creation-timestamp: uint,
    verification-score: uint,
    authenticity-score: uint,
    temporal-accuracy: uint,
    last-verification: uint,
    verification-count: uint,
    locked: bool,
    verified: bool
  }
)

;; Define verification history
(define-map verification-history
  { verification-id: uint }
  {
    record-id: uint,
    verifier: principal,
    verification-timestamp: uint,
    score-before: uint,
    score-after: uint,
    verification-method: (string-ascii 64),
    temporal-check: bool,
    success: bool
  }
)

;; Define authenticity certificates
(define-map authenticity-certificates
  { certificate-id: uint }
  {
    record-id: uint,
    issuer: principal,
    issue-timestamp: uint,
    expiry-timestamp: uint,
    certificate-level: (string-ascii 32),
    valid: bool
  }
)

;; Define temporal consistency tracking
(define-map temporal-tracking
  { record-id: uint, timestamp: uint }
  {
    consistency-score: uint,
    verified-by: principal,
    accuracy-level: uint,
    temporal-drift: uint
  }
)

;; Define verifier reputation
(define-map verifier-reputation
  { verifier: principal }
  {
    total-verifications: uint,
    successful-verifications: uint,
    reputation-score: uint,
    trust-level: uint,
    last-activity: uint
  }
)

;; Counters for unique IDs
(define-data-var next-record-id uint u1)
(define-data-var next-verification-id uint u1)
(define-data-var next-certificate-id uint u1)

;; Public functions

;; Submit a new record for tracking and verification
(define-public (submit-record (data-hash (buff 32)) (initial-verification-score uint))
  (let 
    (
      (record-id (var-get next-record-id))
    )
    (asserts! (var-get verification-system-active) (err ERR-VERIFICATION-FAILED))
    (asserts! (<= initial-verification-score u100) (err ERR-INVALID-VERIFICATION-SCORE))
    
    ;; Create record entry
    (map-set record-data
      { record-id: record-id }
      {
        data-hash: data-hash,
        creator: tx-sender,
        creation-timestamp: stacks-block-height,
        verification-score: initial-verification-score,
        authenticity-score: initial-verification-score,
        temporal-accuracy: u100,
        last-verification: stacks-block-height,
        verification-count: u1,
        locked: false,
        verified: (>= initial-verification-score MIN-VERIFICATION-SCORE)
      }
    )
    
    ;; Initialize temporal tracking
    (map-set temporal-tracking
      { record-id: record-id, timestamp: stacks-block-height }
      {
        consistency-score: u100,
        verified-by: tx-sender,
        accuracy-level: u95,
        temporal-drift: u0
      }
    )
    
    ;; Update counters
    (var-set next-record-id (+ record-id u1))
    (var-set total-records-tracked (+ (var-get total-records-tracked) u1))
    
    (print {
      event: "record-submitted",
      record-id: record-id,
      creator: tx-sender,
      verification-score: initial-verification-score
    })
    
    (ok record-id)
  )
)

;; Verify record authenticity and temporal accuracy
(define-public (verify-record (record-id uint) (verification-method (string-ascii 64)))
  (let 
    (
      (record-info (unwrap! (map-get? record-data { record-id: record-id }) (err ERR-RECORD-NOT-EXISTS)))
      (verification-id (var-get next-verification-id))
      (verifier-info (default-to
        { total-verifications: u0, successful-verifications: u0, reputation-score: u50, trust-level: u1, last-activity: u0 }
        (map-get? verifier-reputation { verifier: tx-sender })
      ))
      (temporal-check-passed (check-temporal-consistency record-id))
      (new-verification-score (calculate-verification-score record-id (get reputation-score verifier-info) temporal-check-passed))
    )
    (asserts! (var-get verification-system-active) (err ERR-VERIFICATION-FAILED))
    (asserts! (not (get locked record-info)) (err ERR-RECORD-LOCKED))
    (asserts! (< (get verification-count record-info) MAX-VERIFICATION-ATTEMPTS) (err ERR-VERIFICATION-FAILED))
    
    ;; Record verification attempt
    (map-set verification-history
      { verification-id: verification-id }
      {
        record-id: record-id,
        verifier: tx-sender,
        verification-timestamp: stacks-block-height,
        score-before: (get verification-score record-info),
        score-after: new-verification-score,
        verification-method: verification-method,
        temporal-check: temporal-check-passed,
        success: (>= new-verification-score MIN-VERIFICATION-SCORE)
      }
    )
    
    ;; Update record data
    (map-set record-data
      { record-id: record-id }
      (merge record-info {
        verification-score: new-verification-score,
        authenticity-score: (calculate-authenticity-score record-id new-verification-score),
        temporal-accuracy: (if temporal-check-passed u100 u60),
        last-verification: stacks-block-height,
        verification-count: (+ (get verification-count record-info) u1),
        verified: (>= new-verification-score MIN-VERIFICATION-SCORE)
      })
    )
    
    ;; Update verifier reputation
    (map-set verifier-reputation
      { verifier: tx-sender }
      {
        total-verifications: (+ (get total-verifications verifier-info) u1),
        successful-verifications: (+ (get successful-verifications verifier-info)
                                    (if (>= new-verification-score MIN-VERIFICATION-SCORE) u1 u0)),
        reputation-score: (update-reputation-score verifier-info (>= new-verification-score MIN-VERIFICATION-SCORE)),
        trust-level: (calculate-trust-level (get total-verifications verifier-info) (get successful-verifications verifier-info)),
        last-activity: stacks-block-height
      }
    )
    
    ;; Update global counters
    (var-set next-verification-id (+ verification-id u1))
    (var-set total-verifications-performed (+ (var-get total-verifications-performed) u1))
    
    (print {
      event: "record-verified",
      record-id: record-id,
      verifier: tx-sender,
      new-score: new-verification-score,
      temporal-check: temporal-check-passed
    })
    
    (ok new-verification-score)
  )
)

;; Issue authenticity certificate
(define-public (issue-authenticity-certificate (record-id uint) (certificate-level (string-ascii 32)))
  (let 
    (
      (record-info (unwrap! (map-get? record-data { record-id: record-id }) (err ERR-RECORD-NOT-EXISTS)))
      (certificate-id (var-get next-certificate-id))
      (verifier-info (unwrap! (map-get? verifier-reputation { verifier: tx-sender }) (err ERR-UNAUTHORIZED)))
    )
    (asserts! (var-get verification-system-active) (err ERR-VERIFICATION-FAILED))
    (asserts! (get verified record-info) (err ERR-VERIFICATION-FAILED))
    (asserts! (>= (get trust-level verifier-info) u3) (err ERR-INSUFFICIENT-VERIFICATION-POWER))
    (asserts! (>= (get authenticity-score record-info) (var-get global-authenticity-threshold)) (err ERR-VERIFICATION-FAILED))
    
    ;; Issue certificate
    (map-set authenticity-certificates
      { certificate-id: certificate-id }
      {
        record-id: record-id,
        issuer: tx-sender,
        issue-timestamp: stacks-block-height,
        expiry-timestamp: (+ stacks-block-height VERIFICATION-VALIDITY-BLOCKS),
        certificate-level: certificate-level,
        valid: true
      }
    )
    
    ;; Update certificate counter
    (var-set next-certificate-id (+ certificate-id u1))
    
    (print {
      event: "authenticity-certificate-issued",
      certificate-id: certificate-id,
      record-id: record-id,
      issuer: tx-sender,
      level: certificate-level
    })
    
    (ok certificate-id)
  )
)

;; Lock/unlock record for verification
(define-public (toggle-record-lock (record-id uint))
  (let 
    (
      (record-info (unwrap! (map-get? record-data { record-id: record-id }) (err ERR-RECORD-NOT-EXISTS)))
    )
    (asserts! (or (is-eq tx-sender (get creator record-info)) (is-eq tx-sender CONTRACT-OWNER)) (err ERR-UNAUTHORIZED))
    
    ;; Toggle lock status
    (map-set record-data
      { record-id: record-id }
      (merge record-info {
        locked: (not (get locked record-info))
      })
    )
    
    (print {
      event: "record-lock-toggled",
      record-id: record-id,
      locked: (not (get locked record-info))
    })
    
    (ok (not (get locked record-info)))
  )
)

;; Admin function to set authenticity threshold
(define-public (set-authenticity-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) (err ERR-UNAUTHORIZED))
    (asserts! (<= new-threshold u100) (err ERR-INVALID-VERIFICATION-SCORE))
    
    (var-set global-authenticity-threshold new-threshold)
    
    (print {
      event: "authenticity-threshold-updated",
      new-threshold: new-threshold
    })
    
    (ok true)
  )
)

;; Admin function to toggle verification system
(define-public (toggle-verification-system)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) (err ERR-UNAUTHORIZED))
    
    (var-set verification-system-active (not (var-get verification-system-active)))
    
    (print {
      event: "verification-system-toggled",
      active: (var-get verification-system-active)
    })
    
    (ok (var-get verification-system-active))
  )
)

;; Private functions

;; Check temporal consistency of record
(define-private (check-temporal-consistency (record-id uint))
  (let 
    (
      (record-info (unwrap! (map-get? record-data { record-id: record-id }) false))
      (time-since-creation (- stacks-block-height (get creation-timestamp record-info)))
      (time-since-verification (- stacks-block-height (get last-verification record-info)))
    )
    (and
      (<= time-since-creation (* TEMPORAL-WINDOW-BLOCKS u365)) ;; Record not too old
      (<= time-since-verification VERIFICATION-VALIDITY-BLOCKS) ;; Recent verification
    )
  )
)

;; Calculate new verification score
(define-private (calculate-verification-score (record-id uint) (verifier-rep uint) (temporal-check bool))
  (let 
    (
      (record-info (unwrap! (map-get? record-data { record-id: record-id }) u0))
      (base-score (get verification-score record-info))
      (reputation-bonus (/ verifier-rep u10))
      (temporal-bonus (if temporal-check u10 u0))
      (verification-penalty (if (> (get verification-count record-info) u1) u5 u0))
    )
    (let ((temp-score (+ (- (+ base-score reputation-bonus temporal-bonus) verification-penalty) u0)))
      (if (> temp-score u100) u100 (if (< temp-score u0) u0 temp-score)))
  )
)

;; Calculate authenticity score
(define-private (calculate-authenticity-score (record-id uint) (verification-score uint))
  (let 
    (
      (record-info (unwrap! (map-get? record-data { record-id: record-id }) u0))
      (temporal-factor (get temporal-accuracy record-info))
      (weighted-score (/ (+ (* verification-score u7) (* temporal-factor u3)) u10))
    )
    (if (> weighted-score u100) u100 weighted-score)
  )
)

;; Update verifier reputation score
(define-private (update-reputation-score (verifier-info (tuple (total-verifications uint) (successful-verifications uint) (reputation-score uint) (trust-level uint) (last-activity uint))) (success bool))
  (let 
    (
      (current-score (get reputation-score verifier-info))
      (adjustment (if success u2 (- u0 u3)))
    )
    (let ((new-score (+ current-score adjustment)))
      (if (> new-score u100) u100 (if (< new-score u0) u0 new-score)))
  )
)

;; Calculate trust level
(define-private (calculate-trust-level (total uint) (successful uint))
  (if (is-eq total u0)
    u1
    (let 
      (
        (success-rate (/ (* successful u100) total))
      )
      (if (>= success-rate u95) u5
        (if (>= success-rate u85) u4
          (if (>= success-rate u70) u3
            (if (>= success-rate u50) u2
              u1
            )
          )
        )
      )
    )
  )
)

;; Read-only functions

;; Get record information
(define-read-only (get-record-info (record-id uint))
  (map-get? record-data { record-id: record-id })
)

;; Get verification history
(define-read-only (get-verification-history (verification-id uint))
  (map-get? verification-history { verification-id: verification-id })
)

;; Get authenticity certificate
(define-read-only (get-authenticity-certificate (certificate-id uint))
  (map-get? authenticity-certificates { certificate-id: certificate-id })
)

;; Get temporal tracking info
(define-read-only (get-temporal-tracking (record-id uint) (timestamp uint))
  (map-get? temporal-tracking { record-id: record-id, timestamp: timestamp })
)

;; Get verifier reputation
(define-read-only (get-verifier-reputation (verifier principal))
  (map-get? verifier-reputation { verifier: verifier })
)

;; Check if record is verified
(define-read-only (is-record-verified (record-id uint))
  (match (map-get? record-data { record-id: record-id })
    record-info (ok (get verified record-info))
    (err ERR-RECORD-NOT-EXISTS)
  )
)

;; Get record verification score
(define-read-only (get-verification-score (record-id uint))
  (match (map-get? record-data { record-id: record-id })
    record-info (ok (get verification-score record-info))
    (err ERR-RECORD-NOT-EXISTS)
  )
)

;; Get record authenticity score
(define-read-only (get-authenticity-score (record-id uint))
  (match (map-get? record-data { record-id: record-id })
    record-info (ok (get authenticity-score record-info))
    (err ERR-RECORD-NOT-EXISTS)
  )
)

;; Check certificate validity
(define-read-only (is-certificate-valid (certificate-id uint))
  (match (map-get? authenticity-certificates { certificate-id: certificate-id })
    cert-info (ok (and (get valid cert-info) (> (get expiry-timestamp cert-info) stacks-block-height)))
    (err ERR-RECORD-NOT-EXISTS)
  )
)

;; Get verification system statistics
(define-read-only (get-verification-stats)
  {
    total-records: (var-get total-records-tracked),
    total-verifications: (var-get total-verifications-performed),
    authenticity-threshold: (var-get global-authenticity-threshold),
    system-active: (var-get verification-system-active),
    min-verification-score: MIN-VERIFICATION-SCORE
  }
)

;; title: data-verification-tracker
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

