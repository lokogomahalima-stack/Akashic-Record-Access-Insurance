;; Information Field Monitor Contract
;; Real-time universal information field stability and access tracking

;; Define error constants
(define-constant ERR-UNAUTHORIZED u100)
(define-constant ERR-INVALID-FIELD-ID u101)
(define-constant ERR-FIELD-NOT-EXISTS u102)
(define-constant ERR-INVALID-STABILITY-SCORE u103)
(define-constant ERR-INSUFFICIENT-BALANCE u104)
(define-constant ERR-MONITORING-INACTIVE u105)

;; Define contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Define data variables
(define-data-var global-stability-threshold uint u70)
(define-data-var monitoring-fee uint u10)
(define-data-var total-fields-monitored uint u0)
(define-data-var emergency-shutdown bool false)

;; Define field monitoring data structure
(define-map field-data
  { field-id: uint }
  {
    stability-score: uint,
    last-update: uint,
    access-count: uint,
    anomaly-count: uint,
    monitor-address: principal,
    active: bool
  }
)

;; Define field disruption events
(define-map disruption-events
  { event-id: uint }
  {
    field-id: uint,
    severity: uint,
    timestamp: uint,
    description: (string-ascii 256),
    resolved: bool
  }
)

;; Define access patterns tracking
(define-map access-patterns
  { field-id: uint, user: principal }
  {
    total-accesses: uint,
    last-access: uint,
    risk-score: uint,
    blocked: bool
  }
)

;; Define balances for monitoring fees
(define-map balances principal uint)

;; Counter for unique IDs
(define-data-var next-field-id uint u1)
(define-data-var next-event-id uint u1)

;; Public functions

;; Initialize a new information field for monitoring
(define-public (initialize-field-monitoring (stability-score uint) (description (string-ascii 256)))
  (let 
    (
      (field-id (var-get next-field-id))
      (current-balance (default-to u0 (map-get? balances tx-sender)))
      (required-fee (var-get monitoring-fee))
    )
    (asserts! (not (var-get emergency-shutdown)) (err ERR-MONITORING-INACTIVE))
    (asserts! (>= stability-score u0) (err ERR-INVALID-STABILITY-SCORE))
    (asserts! (<= stability-score u100) (err ERR-INVALID-STABILITY-SCORE))
    (asserts! (>= current-balance required-fee) (err ERR-INSUFFICIENT-BALANCE))
    
    ;; Deduct monitoring fee
    (map-set balances tx-sender (- current-balance required-fee))
    
    ;; Initialize field data
    (map-set field-data
      { field-id: field-id }
      {
        stability-score: stability-score,
        last-update: stacks-block-height,
        access-count: u0,
        anomaly-count: u0,
        monitor-address: tx-sender,
        active: true
      }
    )
    
    ;; Update counters
    (var-set next-field-id (+ field-id u1))
    (var-set total-fields-monitored (+ (var-get total-fields-monitored) u1))
    
    (print {
      event: "field-monitoring-initialized",
      field-id: field-id,
      monitor: tx-sender,
      stability-score: stability-score
    })
    
    (ok field-id)
  )
)

;; Update field stability score
(define-public (update-stability-score (field-id uint) (new-score uint))
  (let 
    (
      (field-info (unwrap! (map-get? field-data { field-id: field-id }) (err ERR-FIELD-NOT-EXISTS)))
    )
    (asserts! (not (var-get emergency-shutdown)) (err ERR-MONITORING-INACTIVE))
    (asserts! (is-eq (get monitor-address field-info) tx-sender) (err ERR-UNAUTHORIZED))
    (asserts! (get active field-info) (err ERR-FIELD-NOT-EXISTS))
    (asserts! (<= new-score u100) (err ERR-INVALID-STABILITY-SCORE))
    
    ;; Check if score dropped below threshold
    (if (< new-score (var-get global-stability-threshold))
      (begin
        (unwrap! (record-disruption-event field-id u3 "Stability threshold breach") (err ERR-FIELD-NOT-EXISTS))
        true
      )
      true
    )
    
    ;; Update field data
    (map-set field-data
      { field-id: field-id }
      (merge field-info {
        stability-score: new-score,
        last-update: stacks-block-height,
        anomaly-count: (if (< new-score (var-get global-stability-threshold))
                         (+ (get anomaly-count field-info) u1)
                         (get anomaly-count field-info))
      })
    )
    
    (print {
      event: "stability-score-updated",
      field-id: field-id,
      new-score: new-score,
      previous-score: (get stability-score field-info)
    })
    
    (ok true)
  )
)

;; Record access to information field
(define-public (record-field-access (field-id uint))
  (let 
    (
      (field-info (unwrap! (map-get? field-data { field-id: field-id }) (err ERR-FIELD-NOT-EXISTS)))
      (access-info (default-to
        { total-accesses: u0, last-access: u0, risk-score: u0, blocked: false }
        (map-get? access-patterns { field-id: field-id, user: tx-sender })
      ))
    )
    (asserts! (not (var-get emergency-shutdown)) (err ERR-MONITORING-INACTIVE))
    (asserts! (get active field-info) (err ERR-FIELD-NOT-EXISTS))
    (asserts! (not (get blocked access-info)) (err ERR-UNAUTHORIZED))
    
    ;; Update field access count
    (map-set field-data
      { field-id: field-id }
      (merge field-info {
        access-count: (+ (get access-count field-info) u1),
        last-update: stacks-block-height
      })
    )
    
    ;; Update user access patterns
    (map-set access-patterns
      { field-id: field-id, user: tx-sender }
      {
        total-accesses: (+ (get total-accesses access-info) u1),
        last-access: stacks-block-height,
        risk-score: (calculate-risk-score (+ (get total-accesses access-info) u1)),
        blocked: false
      }
    )
    
    (print {
      event: "field-access-recorded",
      field-id: field-id,
      user: tx-sender,
      total-accesses: (+ (get total-accesses access-info) u1)
    })
    
    (ok true)
  )
)

;; Deposit monitoring fees
(define-public (deposit-monitoring-fee (amount uint))
  (let 
    (
      (current-balance (default-to u0 (map-get? balances tx-sender)))
    )
    (asserts! (> amount u0) (err ERR-INSUFFICIENT-BALANCE))
    
    ;; Update balance
    (map-set balances tx-sender (+ current-balance amount))
    
    (print {
      event: "monitoring-fee-deposited",
      user: tx-sender,
      amount: amount,
      new-balance: (+ current-balance amount)
    })
    
    (ok (+ current-balance amount))
  )
)

;; Admin function to set stability threshold
(define-public (set-stability-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) (err ERR-UNAUTHORIZED))
    (asserts! (<= new-threshold u100) (err ERR-INVALID-STABILITY-SCORE))
    
    (var-set global-stability-threshold new-threshold)
    
    (print {
      event: "stability-threshold-updated",
      new-threshold: new-threshold
    })
    
    (ok true)
  )
)

;; Emergency shutdown toggle
(define-public (toggle-emergency-shutdown)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) (err ERR-UNAUTHORIZED))
    
    (var-set emergency-shutdown (not (var-get emergency-shutdown)))
    
    (print {
      event: "emergency-shutdown-toggled",
      active: (var-get emergency-shutdown)
    })
    
    (ok (var-get emergency-shutdown))
  )
)

;; Private functions

;; Record disruption event
(define-private (record-disruption-event (field-id uint) (severity uint) (description (string-ascii 256)))
  (let 
    (
      (event-id (var-get next-event-id))
    )
    (map-set disruption-events
      { event-id: event-id }
      {
        field-id: field-id,
        severity: severity,
        timestamp: stacks-block-height,
        description: description,
        resolved: false
      }
    )
    
    (var-set next-event-id (+ event-id u1))
    
    (print {
      event: "disruption-event-recorded",
      event-id: event-id,
      field-id: field-id,
      severity: severity
    })
    
    (ok event-id)
  )
)

;; Calculate risk score based on access frequency
(define-private (calculate-risk-score (access-count uint))
  (if (> access-count u100)
    u90
    (if (> access-count u50)
      u60
      (if (> access-count u20)
        u30
        u10
      )
    )
  )
)

;; Read-only functions

;; Get field information
(define-read-only (get-field-info (field-id uint))
  (map-get? field-data { field-id: field-id })
)

;; Get current stability score
(define-read-only (get-stability-score (field-id uint))
  (match (map-get? field-data { field-id: field-id })
    field-info (ok (get stability-score field-info))
    (err ERR-FIELD-NOT-EXISTS)
  )
)

;; Get disruption event details
(define-read-only (get-disruption-event (event-id uint))
  (map-get? disruption-events { event-id: event-id })
)

;; Get user access patterns
(define-read-only (get-access-pattern (field-id uint) (user principal))
  (map-get? access-patterns { field-id: field-id, user: user })
)

;; Get user balance
(define-read-only (get-user-balance (user principal))
  (default-to u0 (map-get? balances user))
)

;; Get global stability threshold
(define-read-only (get-stability-threshold)
  (var-get global-stability-threshold)
)

;; Get monitoring statistics
(define-read-only (get-monitoring-stats)
  {
    total-fields: (var-get total-fields-monitored),
    stability-threshold: (var-get global-stability-threshold),
    monitoring-fee: (var-get monitoring-fee),
    emergency-shutdown: (var-get emergency-shutdown)
  }
)

;; Check if field is stable
(define-read-only (is-field-stable (field-id uint))
  (match (map-get? field-data { field-id: field-id })
    field-info (ok (>= (get stability-score field-info) (var-get global-stability-threshold)))
    (err ERR-FIELD-NOT-EXISTS)
  )
)

;; title: information-field-monitor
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

