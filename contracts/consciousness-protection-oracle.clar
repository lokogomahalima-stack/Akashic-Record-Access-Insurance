;; Consciousness Protection Oracle Contract
;; Mental shielding and information overload prevention system

;; Define error constants
(define-constant ERR-UNAUTHORIZED u200)
(define-constant ERR-INVALID-USER u201)
(define-constant ERR-PROTECTION-NOT-ACTIVE u202)
(define-constant ERR-OVERLOAD-DETECTED u203)
(define-constant ERR-INSUFFICIENT-SHIELD-POWER u204)
(define-constant ERR-INVALID-EXPOSURE-LEVEL u205)
(define-constant ERR-SHIELD-COOLDOWN-ACTIVE u206)
(define-constant ERR-RECOVERY-IN-PROGRESS u207)

;; Define contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Define maximum safe exposure limits
(define-constant MAX-SAFE-EXPOSURE u80)
(define-constant CRITICAL-EXPOSURE u95)
(define-constant SHIELD-COOLDOWN-BLOCKS u10)
(define-constant RECOVERY-DURATION u50)

;; Define data variables
(define-data-var global-protection-active bool true)
(define-data-var total-protected-users uint u0)
(define-data-var emergency-protocol-active bool false)
(define-data-var base-shield-strength uint u75)

;; Define consciousness monitoring data
(define-map consciousness-data
  { user: principal }
  {
    current-exposure: uint,
    max-exposure-reached: uint,
    protection-level: uint,
    shield-active: bool,
    last-shield-activation: uint,
    overload-count: uint,
    mental-stability-score: uint
  }
)

;; Define protection barriers
(define-map protection-barriers
  { barrier-id: uint }
  {
    user: principal,
    strength: uint,
    duration: uint,
    activation-block: uint,
    barrier-type: (string-ascii 32),
    active: bool
  }
)

;; Define overload incidents
(define-map overload-incidents
  { incident-id: uint }
  {
    user: principal,
    exposure-level: uint,
    severity: uint,
    timestamp: uint,
    recovery-protocol: (string-ascii 128),
    resolved: bool
  }
)

;; Define recovery protocols
(define-map recovery-sessions
  { user: principal }
  {
    session-start: uint,
    protocol-type: (string-ascii 64),
    progress: uint,
    estimated-completion: uint,
    active: bool
  }
)

;; Counters for unique IDs
(define-data-var next-barrier-id uint u1)
(define-data-var next-incident-id uint u1)

;; Public functions

;; Initialize consciousness protection for a user
(define-public (initialize-protection (initial-exposure uint))
  (begin
    (asserts! (var-get global-protection-active) (err ERR-PROTECTION-NOT-ACTIVE))
    (asserts! (<= initial-exposure u100) (err ERR-INVALID-EXPOSURE-LEVEL))
    
    ;; Initialize user consciousness data
    (map-set consciousness-data
      { user: tx-sender }
      {
        current-exposure: initial-exposure,
        max-exposure-reached: initial-exposure,
        protection-level: (var-get base-shield-strength),
        shield-active: true,
        last-shield-activation: stacks-block-height,
        overload-count: u0,
        mental-stability-score: u100
      }
    )
    
    ;; Update global counter
    (var-set total-protected-users (+ (var-get total-protected-users) u1))
    
    (print {
      event: "protection-initialized",
      user: tx-sender,
      initial-exposure: initial-exposure,
      protection-level: (var-get base-shield-strength)
    })
    
    (ok true)
  )
)

;; Update consciousness exposure level
(define-public (update-exposure (new-exposure uint))
  (let 
    (
      (user-data (unwrap! (map-get? consciousness-data { user: tx-sender }) (err ERR-INVALID-USER)))
      (shield-needed (> new-exposure MAX-SAFE-EXPOSURE))
    )
    (asserts! (var-get global-protection-active) (err ERR-PROTECTION-NOT-ACTIVE))
    (asserts! (<= new-exposure u100) (err ERR-INVALID-EXPOSURE-LEVEL))
    
    ;; Check for overload condition
    (if (>= new-exposure CRITICAL-EXPOSURE)
      (begin
        (unwrap! (trigger-overload-protocol tx-sender new-exposure) (err ERR-OVERLOAD-DETECTED))
        true
      )
      true
    )
    
    ;; Activate shield if needed
    (if (and shield-needed (not (get shield-active user-data)))
      (begin
        (unwrap! (activate-protection-shield tx-sender) (err ERR-INSUFFICIENT-SHIELD-POWER))
        true
      )
      true
    )
    
    ;; Update consciousness data
    (map-set consciousness-data
      { user: tx-sender }
      (merge user-data {
        current-exposure: new-exposure,
        max-exposure-reached: (if (> new-exposure (get max-exposure-reached user-data))
                                new-exposure
                                (get max-exposure-reached user-data)),
        mental-stability-score: (calculate-stability-score new-exposure (get overload-count user-data))
      })
    )
    
    (print {
      event: "exposure-updated",
      user: tx-sender,
      new-exposure: new-exposure,
      shield-activated: shield-needed
    })
    
    (ok true)
  )
)

;; Manually activate protection shield
(define-public (activate-protection-shield (target-user principal))
  (let 
    (
      (user-data (unwrap! (map-get? consciousness-data { user: target-user }) (err ERR-INVALID-USER)))
      (barrier-id (var-get next-barrier-id))
      (cooldown-passed (>= (- stacks-block-height (get last-shield-activation user-data)) SHIELD-COOLDOWN-BLOCKS))
    )
    (asserts! (var-get global-protection-active) (err ERR-PROTECTION-NOT-ACTIVE))
    (asserts! (or (is-eq tx-sender target-user) (is-eq tx-sender CONTRACT-OWNER)) (err ERR-UNAUTHORIZED))
    (asserts! cooldown-passed (err ERR-SHIELD-COOLDOWN-ACTIVE))
    
    ;; Create protection barrier
    (map-set protection-barriers
      { barrier-id: barrier-id }
      {
        user: target-user,
        strength: (get protection-level user-data),
        duration: u20,
        activation-block: stacks-block-height,
        barrier-type: "mental-shield",
        active: true
      }
    )
    
    ;; Update user data
    (map-set consciousness-data
      { user: target-user }
      (merge user-data {
        shield-active: true,
        last-shield-activation: stacks-block-height
      })
    )
    
    ;; Update barrier counter
    (var-set next-barrier-id (+ barrier-id u1))
    
    (print {
      event: "protection-shield-activated",
      user: target-user,
      barrier-id: barrier-id,
      strength: (get protection-level user-data)
    })
    
    (ok barrier-id)
  )
)

;; Start recovery protocol
(define-public (start-recovery-protocol (protocol-type (string-ascii 64)))
  (let 
    (
      (user-data (unwrap! (map-get? consciousness-data { user: tx-sender }) (err ERR-INVALID-USER)))
      (existing-session (map-get? recovery-sessions { user: tx-sender }))
    )
    (asserts! (var-get global-protection-active) (err ERR-PROTECTION-NOT-ACTIVE))
    (asserts! (match existing-session
                some-session (not (get active some-session))
                true
              ) (err ERR-RECOVERY-IN-PROGRESS))
    
    ;; Initialize recovery session
    (map-set recovery-sessions
      { user: tx-sender }
      {
        session-start: stacks-block-height,
        protocol-type: protocol-type,
        progress: u0,
        estimated-completion: (+ stacks-block-height RECOVERY-DURATION),
        active: true
      }
    )
    
    (print {
      event: "recovery-protocol-started",
      user: tx-sender,
      protocol-type: protocol-type,
      duration: RECOVERY-DURATION
    })
    
    (ok true)
  )
)

;; Update recovery progress
(define-public (update-recovery-progress (progress uint))
  (let 
    (
      (session-data (unwrap! (map-get? recovery-sessions { user: tx-sender }) (err ERR-RECOVERY-IN-PROGRESS)))
      (user-data (unwrap! (map-get? consciousness-data { user: tx-sender }) (err ERR-INVALID-USER)))
    )
    (asserts! (var-get global-protection-active) (err ERR-PROTECTION-NOT-ACTIVE))
    (asserts! (get active session-data) (err ERR-RECOVERY-IN-PROGRESS))
    (asserts! (<= progress u100) (err ERR-INVALID-EXPOSURE-LEVEL))
    
    ;; Update session progress
    (map-set recovery-sessions
      { user: tx-sender }
      (merge session-data {
        progress: progress,
        active: (< progress u100)
      })
    )
    
    ;; If recovery complete, improve mental stability
    (if (>= progress u100)
      (map-set consciousness-data
        { user: tx-sender }
        (merge user-data {
          mental-stability-score: (if (> (+ (get mental-stability-score user-data) u20) u100) u100 (+ (get mental-stability-score user-data) u20)),
          current-exposure: (if (< (get current-exposure user-data) u15) u0 (- (get current-exposure user-data) u15))
        })
      )
      true
    )
    
    (print {
      event: "recovery-progress-updated",
      user: tx-sender,
      progress: progress,
      completed: (>= progress u100)
    })
    
    (ok true)
  )
)

;; Admin function to toggle emergency protocol
(define-public (toggle-emergency-protocol)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) (err ERR-UNAUTHORIZED))
    
    (var-set emergency-protocol-active (not (var-get emergency-protocol-active)))
    
    (print {
      event: "emergency-protocol-toggled",
      active: (var-get emergency-protocol-active)
    })
    
    (ok (var-get emergency-protocol-active))
  )
)

;; Admin function to set base shield strength
(define-public (set-base-shield-strength (new-strength uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) (err ERR-UNAUTHORIZED))
    (asserts! (<= new-strength u100) (err ERR-INVALID-EXPOSURE-LEVEL))
    
    (var-set base-shield-strength new-strength)
    
    (print {
      event: "base-shield-strength-updated",
      new-strength: new-strength
    })
    
    (ok true)
  )
)

;; Private functions

;; Trigger overload protocol
(define-private (trigger-overload-protocol (user principal) (exposure-level uint))
  (let 
    (
      (incident-id (var-get next-incident-id))
      (user-data (unwrap! (map-get? consciousness-data { user: user }) (err ERR-INVALID-USER)))
      (severity (if (>= exposure-level u99) u5 u3))
    )
    ;; Record overload incident
    (map-set overload-incidents
      { incident-id: incident-id }
      {
        user: user,
        exposure-level: exposure-level,
        severity: severity,
        timestamp: stacks-block-height,
        recovery-protocol: "emergency-stabilization",
        resolved: false
      }
    )
    
    ;; Update user overload count
    (map-set consciousness-data
      { user: user }
      (merge user-data {
        overload-count: (+ (get overload-count user-data) u1),
        mental-stability-score: (if (< (get mental-stability-score user-data) u30) u10 (- (get mental-stability-score user-data) u30))
      })
    )
    
    ;; Update incident counter
    (var-set next-incident-id (+ incident-id u1))
    
    (print {
      event: "overload-protocol-triggered",
      user: user,
      incident-id: incident-id,
      exposure-level: exposure-level,
      severity: severity
    })
    
    (ok incident-id)
  )
)

;; Calculate mental stability score
(define-private (calculate-stability-score (exposure uint) (overload-count uint))
  (let 
    (
      (base-score u100)
      (exposure-penalty (* exposure u1))
      (overload-penalty (* overload-count u10))
      (total-penalty (+ exposure-penalty overload-penalty))
    )
    (if (> total-penalty base-score)
      u0
      (- base-score total-penalty)
    )
  )
)

;; Read-only functions

;; Get consciousness data for user
(define-read-only (get-consciousness-data (user principal))
  (map-get? consciousness-data { user: user })
)

;; Get protection barrier info
(define-read-only (get-protection-barrier (barrier-id uint))
  (map-get? protection-barriers { barrier-id: barrier-id })
)

;; Get overload incident details
(define-read-only (get-overload-incident (incident-id uint))
  (map-get? overload-incidents { incident-id: incident-id })
)

;; Get recovery session info
(define-read-only (get-recovery-session (user principal))
  (map-get? recovery-sessions { user: user })
)

;; Check if user is protected
(define-read-only (is-user-protected (user principal))
  (match (map-get? consciousness-data { user: user })
    user-data (ok (get shield-active user-data))
    (err ERR-INVALID-USER)
  )
)

;; Get current exposure level
(define-read-only (get-current-exposure (user principal))
  (match (map-get? consciousness-data { user: user })
    user-data (ok (get current-exposure user-data))
    (err ERR-INVALID-USER)
  )
)

;; Get mental stability score
(define-read-only (get-mental-stability (user principal))
  (match (map-get? consciousness-data { user: user })
    user-data (ok (get mental-stability-score user-data))
    (err ERR-INVALID-USER)
  )
)

;; Check if exposure is safe
(define-read-only (is-exposure-safe (exposure-level uint))
  (<= exposure-level MAX-SAFE-EXPOSURE)
)

;; Get protection statistics
(define-read-only (get-protection-stats)
  {
    total-protected-users: (var-get total-protected-users),
    base-shield-strength: (var-get base-shield-strength),
    emergency-protocol-active: (var-get emergency-protocol-active),
    global-protection-active: (var-get global-protection-active),
    max-safe-exposure: MAX-SAFE-EXPOSURE,
    critical-exposure: CRITICAL-EXPOSURE
  }
)


