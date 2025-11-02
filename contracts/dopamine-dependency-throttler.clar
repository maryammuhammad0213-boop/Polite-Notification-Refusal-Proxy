;; Dopamine Dependency Throttler
;; Applies rate limits to app-triggered attention siphons

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-rate-limit-exceeded (err u202))
(define-constant err-invalid-parameters (err u203))
(define-constant err-app-suspended (err u204))
(define-constant err-cooldown-active (err u205))

;; Rate limit tier constants
(define-constant tier-relaxed u1)
(define-constant tier-moderate u2)
(define-constant tier-strict u3)
(define-constant tier-aggressive u4)

;; Default rate limits (notifications per block period)
(define-constant default-relaxed-limit u100)
(define-constant default-moderate-limit u50)
(define-constant default-strict-limit u20)
(define-constant default-aggressive-limit u5)

;; Cooldown periods (in blocks)
(define-constant cooldown-short u10)
(define-constant cooldown-medium u50)
(define-constant cooldown-long u100)
(define-constant cooldown-extended u500)

;; Data Variables
(define-data-var total-apps-tracked uint u0)
(define-data-var total-notifications-throttled uint u0)
(define-data-var total-notifications-allowed uint u0)
(define-data-var global-throttle-enabled bool true)

;; Data Maps
(define-map app-metadata
  principal
  {
    app-name: (string-ascii 64),
    category: (string-ascii 32),
    registered-at: uint,
    total-requests: uint,
    throttled-requests: uint,
    is-suspended: bool,
    suspension-reason: (optional (string-ascii 128))
  }
)

(define-map rate-limit-policies
  principal
  {
    tier: uint,
    max-per-period: uint,
    period-blocks: uint,
    cooldown-period: uint,
    enforce-cooldown: bool,
    custom-limits: bool
  }
)

(define-map app-request-tracking
  { app: principal, period-start: uint }
  {
    request-count: uint,
    last-request-block: uint,
    violations: uint
  }
)

(define-map cooldown-status
  principal
  {
    in-cooldown: bool,
    cooldown-start: uint,
    cooldown-end: uint,
    violation-count: uint
  }
)

(define-map user-app-settings
  { user: principal, app: principal }
  {
    custom-tier: (optional uint),
    is-whitelisted: bool,
    is-blacklisted: bool,
    notes: (optional (string-ascii 128))
  }
)

(define-map throttle-analytics
  principal
  {
    total-allowed: uint,
    total-throttled: uint,
    peak-rate: uint,
    last-violation: uint,
    compliance-score: uint
  }
)

;; Private Functions
(define-private (get-rate-limit-for-tier (tier uint))
  (if (is-eq tier tier-relaxed)
    default-relaxed-limit
    (if (is-eq tier tier-moderate)
      default-moderate-limit
      (if (is-eq tier tier-strict)
        default-strict-limit
        default-aggressive-limit
      )
    )
  )
)

(define-private (get-cooldown-for-tier (tier uint))
  (if (is-eq tier tier-relaxed)
    cooldown-short
    (if (is-eq tier tier-moderate)
      cooldown-medium
      (if (is-eq tier tier-strict)
        cooldown-long
        cooldown-extended
      )
    )
  )
)

(define-private (calculate-period-start (current-block uint) (period-blocks uint))
  (- current-block (mod current-block period-blocks))
)

(define-private (is-in-cooldown (app principal))
  (match (map-get? cooldown-status app)
    cooldown-data
      (and (get in-cooldown cooldown-data) (<= stacks-block-height (get cooldown-end cooldown-data)))
    false
  )
)

(define-private (update-analytics (app principal) (was-throttled bool))
  (let
    (
      (current-analytics (default-to
        { total-allowed: u0, total-throttled: u0, peak-rate: u0, last-violation: u0, compliance-score: u100 }
        (map-get? throttle-analytics app)
      ))
      (new-allowed (if was-throttled (get total-allowed current-analytics) (+ (get total-allowed current-analytics) u1)))
      (new-throttled (if was-throttled (+ (get total-throttled current-analytics) u1) (get total-throttled current-analytics)))
      (total-requests (+ new-allowed new-throttled))
      (compliance (if (> total-requests u0) (/ (* new-allowed u100) total-requests) u100))
    )
    (map-set throttle-analytics app {
      total-allowed: new-allowed,
      total-throttled: new-throttled,
      peak-rate: (get peak-rate current-analytics),
      last-violation: (if was-throttled stacks-block-height (get last-violation current-analytics)),
      compliance-score: compliance
    })
  )
)

(define-private (initiate-cooldown (app principal) (policy (tuple (tier uint) (max-per-period uint) (period-blocks uint) (cooldown-period uint) (enforce-cooldown bool) (custom-limits bool))))
  (let
    (
      (cooldown-duration (get cooldown-period policy))
      (current-cooldown (default-to
        { in-cooldown: false, cooldown-start: u0, cooldown-end: u0, violation-count: u0 }
        (map-get? cooldown-status app)
      ))
    )
    (map-set cooldown-status app {
      in-cooldown: true,
      cooldown-start: stacks-block-height,
      cooldown-end: (+ stacks-block-height cooldown-duration),
      violation-count: (+ (get violation-count current-cooldown) u1)
    })
  )
)

;; Public Functions
(define-public (register-app (app-name (string-ascii 64)) (category (string-ascii 32)))
  (begin
    (asserts! (is-none (map-get? app-metadata tx-sender)) err-invalid-parameters)
    (map-set app-metadata tx-sender {
      app-name: app-name,
      category: category,
      registered-at: stacks-block-height,
      total-requests: u0,
      throttled-requests: u0,
      is-suspended: false,
      suspension-reason: none
    })
    (map-set rate-limit-policies tx-sender {
      tier: tier-moderate,
      max-per-period: (get-rate-limit-for-tier tier-moderate),
      period-blocks: u100,
      cooldown-period: (get-cooldown-for-tier tier-moderate),
      enforce-cooldown: true,
      custom-limits: false
    })
    (var-set total-apps-tracked (+ (var-get total-apps-tracked) u1))
    (ok true)
  )
)

(define-public (request-notification-slot (app principal))
  (let
    (
      (app-meta (unwrap! (map-get? app-metadata app) err-not-found))
      (policy (unwrap! (map-get? rate-limit-policies app) err-not-found))
      (period-start (calculate-period-start stacks-block-height (get period-blocks policy)))
      (tracking-key { app: app, period-start: period-start })
      (current-tracking (default-to
        { request-count: u0, last-request-block: u0, violations: u0 }
        (map-get? app-request-tracking tracking-key)
      ))
    )
    (asserts! (not (get is-suspended app-meta)) err-app-suspended)
    (asserts! (var-get global-throttle-enabled) err-invalid-parameters)
    
    ;; Check cooldown status
    (asserts! (not (is-in-cooldown app)) err-cooldown-active)
    
    ;; Check rate limit
    (if (< (get request-count current-tracking) (get max-per-period policy))
      (begin
        ;; Allow request
        (map-set app-request-tracking tracking-key {
          request-count: (+ (get request-count current-tracking) u1),
          last-request-block: stacks-block-height,
          violations: (get violations current-tracking)
        })
        (map-set app-metadata app (merge app-meta { total-requests: (+ (get total-requests app-meta) u1) }))
        (var-set total-notifications-allowed (+ (var-get total-notifications-allowed) u1))
        (update-analytics app false)
        (ok true)
      )
      (begin
        ;; Throttle request
        (map-set app-request-tracking tracking-key {
          request-count: (get request-count current-tracking),
          last-request-block: stacks-block-height,
          violations: (+ (get violations current-tracking) u1)
        })
        (map-set app-metadata app (merge app-meta { 
          total-requests: (+ (get total-requests app-meta) u1),
          throttled-requests: (+ (get throttled-requests app-meta) u1)
        }))
        (var-set total-notifications-throttled (+ (var-get total-notifications-throttled) u1))
        (update-analytics app true)
        (if (get enforce-cooldown policy)
          (initiate-cooldown app policy)
          true
        )
        err-rate-limit-exceeded
      )
    )
  )
)

(define-public (set-app-tier (app principal) (new-tier uint))
  (let
    (
      (policy (unwrap! (map-get? rate-limit-policies app) err-not-found))
    )
    (asserts! (and (>= new-tier tier-relaxed) (<= new-tier tier-aggressive)) err-invalid-parameters)
    (map-set rate-limit-policies app (merge policy {
      tier: new-tier,
      max-per-period: (get-rate-limit-for-tier new-tier),
      cooldown-period: (get-cooldown-for-tier new-tier)
    }))
    (ok true)
  )
)

(define-public (set-custom-rate-limit (app principal) (max-requests uint) (period uint) (cooldown uint))
  (let
    (
      (policy (unwrap! (map-get? rate-limit-policies app) err-not-found))
    )
    (asserts! (> max-requests u0) err-invalid-parameters)
    (asserts! (> period u0) err-invalid-parameters)
    (map-set rate-limit-policies app (merge policy {
      max-per-period: max-requests,
      period-blocks: period,
      cooldown-period: cooldown,
      custom-limits: true
    }))
    (ok true)
  )
)

(define-public (suspend-app (app principal) (reason (string-ascii 128)))
  (let
    (
      (app-meta (unwrap! (map-get? app-metadata app) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set app-metadata app (merge app-meta {
      is-suspended: true,
      suspension-reason: (some reason)
    }))
    (ok true)
  )
)

(define-public (unsuspend-app (app principal))
  (let
    (
      (app-meta (unwrap! (map-get? app-metadata app) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set app-metadata app (merge app-meta {
      is-suspended: false,
      suspension-reason: none
    }))
    (ok true)
  )
)

(define-public (clear-cooldown (app principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-delete cooldown-status app)
    (ok true)
  )
)

(define-public (toggle-global-throttle)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set global-throttle-enabled (not (var-get global-throttle-enabled)))
    (ok (var-get global-throttle-enabled))
  )
)

;; Read-only Functions
(define-read-only (get-app-metadata (app principal))
  (ok (map-get? app-metadata app))
)

(define-read-only (get-rate-limit-policy (app principal))
  (ok (map-get? rate-limit-policies app))
)

(define-read-only (get-current-usage (app principal))
  (let
    (
      (policy (unwrap! (map-get? rate-limit-policies app) err-not-found))
      (period-start (calculate-period-start stacks-block-height (get period-blocks policy)))
      (tracking-key { app: app, period-start: period-start })
    )
    (ok (map-get? app-request-tracking tracking-key))
  )
)

(define-read-only (get-cooldown-status (app principal))
  (ok (map-get? cooldown-status app))
)

(define-read-only (get-app-analytics (app principal))
  (ok (map-get? throttle-analytics app))
)

(define-read-only (get-global-statistics)
  (ok {
    total-apps: (var-get total-apps-tracked),
    total-allowed: (var-get total-notifications-allowed),
    total-throttled: (var-get total-notifications-throttled),
    throttle-enabled: (var-get global-throttle-enabled)
  })
)

(define-read-only (is-app-suspended (app principal))
  (match (map-get? app-metadata app)
    app-data (ok (get is-suspended app-data))
    (ok false)
  )
)

(define-read-only (can-request-slot (app principal))
  (let
    (
      (app-meta (unwrap! (map-get? app-metadata app) err-not-found))
      (policy (unwrap! (map-get? rate-limit-policies app) err-not-found))
      (period-start (calculate-period-start stacks-block-height (get period-blocks policy)))
      (tracking-key { app: app, period-start: period-start })
      (current-tracking (default-to
        { request-count: u0, last-request-block: u0, violations: u0 }
        (map-get? app-request-tracking tracking-key)
      ))
    )
    (ok (and
      (not (get is-suspended app-meta))
      (not (is-in-cooldown app))
      (< (get request-count current-tracking) (get max-per-period policy))
      (var-get global-throttle-enabled)
    ))
  )
)

;; title: dopamine-dependency-throttler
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

