;; Real-Time Embouchure Tracking Contract
;; Manages facial landmark detection, overlay graphics, problem detection,
;; lip firmness measurements, and practice session recordings

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-session-exists (err u104))
(define-constant err-session-not-active (err u105))

;; Data Variables
(define-data-var session-counter uint u0)
(define-data-var measurement-counter uint u0)
(define-data-var problem-counter uint u0)

;; Data Maps

;; Store practice session information
(define-map sessions
  { session-id: uint }
  {
    user: principal,
    start-time: uint,
    end-time: (optional uint),
    session-type: (string-ascii 50),
    is-active: bool,
    total-measurements: uint
  }
)

;; Store facial landmark measurements
(define-map measurements
  { measurement-id: uint }
  {
    session-id: uint,
    timestamp: uint,
    lip-corner-left-x: uint,
    lip-corner-left-y: uint,
    lip-corner-right-x: uint,
    lip-corner-right-y: uint,
    jaw-position-x: uint,
    jaw-position-y: uint,
    lip-firmness-score: uint,
    aperture-size: uint,
    facial-tension-level: uint
  }
)

;; Store detected problems
(define-map problems
  { problem-id: uint }
  {
    session-id: uint,
    measurement-id: uint,
    timestamp: uint,
    problem-type: (string-ascii 50),
    severity: uint,
    description: (string-ascii 200)
  }
)

;; Store user profiles
(define-map user-profiles
  { user: principal }
  {
    total-sessions: uint,
    total-practice-time: uint,
    average-firmness: uint,
    improvement-rate: uint,
    last-session: uint
  }
)

;; Read-only functions

(define-read-only (get-session (session-id uint))
  (map-get? sessions { session-id: session-id })
)

(define-read-only (get-measurement (measurement-id uint))
  (map-get? measurements { measurement-id: measurement-id })
)

(define-read-only (get-problem (problem-id uint))
  (map-get? problems { problem-id: problem-id })
)

(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

(define-read-only (get-session-counter)
  (ok (var-get session-counter))
)

(define-read-only (get-measurement-counter)
  (ok (var-get measurement-counter))
)

(define-read-only (get-problem-counter)
  (ok (var-get problem-counter))
)

;; Calculate embouchure symmetry score
(define-read-only (calculate-symmetry (left-x uint) (left-y uint) (right-x uint) (right-y uint))
  (let
    (
      (x-diff (if (> right-x left-x) (- right-x left-x) (- left-x right-x)))
      (y-diff (if (> right-y left-y) (- right-y left-y) (- left-y right-y)))
      (symmetry-score (if (< (+ x-diff y-diff) u20) u100 (- u100 (/ (+ x-diff y-diff) u2))))
    )
    (ok symmetry-score)
  )
)

;; Public functions

;; Start a new practice session
(define-public (start-session (session-type (string-ascii 50)))
  (let
    (
      (new-session-id (+ (var-get session-counter) u1))
      (user-prof (default-to 
        { total-sessions: u0, total-practice-time: u0, average-firmness: u0, improvement-rate: u0, last-session: u0 }
        (map-get? user-profiles { user: tx-sender })
      ))
    )
    (asserts! (> (len session-type) u0) err-invalid-data)
    (map-set sessions
      { session-id: new-session-id }
      {
        user: tx-sender,
        start-time: stacks-block-height,
        end-time: none,
        session-type: session-type,
        is-active: true,
        total-measurements: u0
      }
    )
    (map-set user-profiles
      { user: tx-sender }
      (merge user-prof { 
        total-sessions: (+ (get total-sessions user-prof) u1),
        last-session: new-session-id
      })
    )
    (var-set session-counter new-session-id)
    (ok new-session-id)
  )
)

;; End an active practice session
(define-public (end-session (session-id uint))
  (let
    (
      (session-data (unwrap! (map-get? sessions { session-id: session-id }) err-not-found))
      (practice-duration (- stacks-block-height (get start-time session-data)))
      (user-prof (unwrap! (map-get? user-profiles { user: (get user session-data) }) err-not-found))
    )
    (asserts! (is-eq (get user session-data) tx-sender) err-unauthorized)
    (asserts! (get is-active session-data) err-session-not-active)
    (map-set sessions
      { session-id: session-id }
      (merge session-data {
        end-time: (some stacks-block-height),
        is-active: false
      })
    )
    (map-set user-profiles
      { user: tx-sender }
      (merge user-prof {
        total-practice-time: (+ (get total-practice-time user-prof) practice-duration)
      })
    )
    (ok true)
  )
)

;; Record a facial landmark measurement
(define-public (record-measurement 
  (session-id uint)
  (lip-left-x uint) (lip-left-y uint)
  (lip-right-x uint) (lip-right-y uint)
  (jaw-x uint) (jaw-y uint)
  (firmness uint) (aperture uint) (tension uint))
  (let
    (
      (session-data (unwrap! (map-get? sessions { session-id: session-id }) err-not-found))
      (new-measurement-id (+ (var-get measurement-counter) u1))
    )
    (asserts! (is-eq (get user session-data) tx-sender) err-unauthorized)
    (asserts! (get is-active session-data) err-session-not-active)
    (asserts! (<= firmness u100) err-invalid-data)
    (asserts! (<= tension u100) err-invalid-data)
    (map-set measurements
      { measurement-id: new-measurement-id }
      {
        session-id: session-id,
        timestamp: stacks-block-height,
        lip-corner-left-x: lip-left-x,
        lip-corner-left-y: lip-left-y,
        lip-corner-right-x: lip-right-x,
        lip-corner-right-y: lip-right-y,
        jaw-position-x: jaw-x,
        jaw-position-y: jaw-y,
        lip-firmness-score: firmness,
        aperture-size: aperture,
        facial-tension-level: tension
      }
    )
    (map-set sessions
      { session-id: session-id }
      (merge session-data {
        total-measurements: (+ (get total-measurements session-data) u1)
      })
    )
    (var-set measurement-counter new-measurement-id)
    (ok new-measurement-id)
  )
)

;; Record a detected problem
(define-public (record-problem 
  (session-id uint)
  (measurement-id uint)
  (problem-type (string-ascii 50))
  (severity uint)
  (description (string-ascii 200)))
  (let
    (
      (session-data (unwrap! (map-get? sessions { session-id: session-id }) err-not-found))
      (measurement-data (unwrap! (map-get? measurements { measurement-id: measurement-id }) err-not-found))
      (new-problem-id (+ (var-get problem-counter) u1))
    )
    (asserts! (is-eq (get user session-data) tx-sender) err-unauthorized)
    (asserts! (is-eq (get session-id measurement-data) session-id) err-invalid-data)
    (asserts! (<= severity u10) err-invalid-data)
    (asserts! (> (len problem-type) u0) err-invalid-data)
    (map-set problems
      { problem-id: new-problem-id }
      {
        session-id: session-id,
        measurement-id: measurement-id,
        timestamp: stacks-block-height,
        problem-type: problem-type,
        severity: severity,
        description: description
      }
    )
    (var-set problem-counter new-problem-id)
    (ok new-problem-id)
  )
)

;; Update user improvement rate
(define-public (update-improvement-rate (user principal) (new-rate uint))
  (let
    (
      (user-prof (unwrap! (map-get? user-profiles { user: user }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate u100) err-invalid-data)
    (map-set user-profiles
      { user: user }
      (merge user-prof { improvement-rate: new-rate })
    )
    (ok true)
  )
)
