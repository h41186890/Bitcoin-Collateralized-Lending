(define-constant ERR_INVALID_POOL_DATA (err u400))
(define-constant ERR_CALCULATION_OVERFLOW (err u401))

(define-constant BASE_RATE u300)
(define-constant OPTIMAL_UTILIZATION u7000)
(define-constant MAX_RATE u2000)
(define-constant MIN_RATE u100)
(define-constant SLOPE_1 u500)
(define-constant SLOPE_2 u5000)

(define-data-var total-rate-adjustments uint u0)
(define-data-var last-rate-update-block uint u0)

(define-map rate-snapshots
  uint
  {
    calculated-rate: uint,
    utilization-rate: uint,
    pool-balance: uint,
    snapshot-block: uint
  }
)

(define-private (calculate-utilization-rate (total-borrowed uint) (total-pool uint))
  (if (is-eq total-pool u0)
    u0
    (/ (* total-borrowed u10000) total-pool)
  )
)

(define-private (apply-utilization-multiplier (base uint) (utilization uint))
  (if (<= utilization OPTIMAL_UTILIZATION)
    (let ((multiplier (/ (* utilization SLOPE_1) OPTIMAL_UTILIZATION)))
      (+ base (/ (* base multiplier) u10000))
    )
    (let 
      (
        (excess-util (- utilization OPTIMAL_UTILIZATION))
        (excess-range (- u10000 OPTIMAL_UTILIZATION))
        (multiplier (/ (* excess-util SLOPE_2) excess-range))
      )
      (+ base (/ (* base (+ SLOPE_1 multiplier)) u10000))
    )
  )
)

(define-public (compute-interest-rate (total-borrowed uint) (total-pool uint) (active-loans uint))
  (let
    (
      (utilization (calculate-utilization-rate total-borrowed total-pool))
      (base-adjusted (apply-utilization-multiplier BASE_RATE utilization))
      (risk-factor (if (> active-loans u50) (/ active-loans u10) u0))
      (final-rate (+ base-adjusted risk-factor))
      (clamped-rate (if (> final-rate MAX_RATE) MAX_RATE (if (< final-rate MIN_RATE) MIN_RATE final-rate)))
      (snapshot-id (+ (var-get total-rate-adjustments) u1))
    )
    (map-set rate-snapshots snapshot-id {
      calculated-rate: clamped-rate,
      utilization-rate: utilization,
      pool-balance: total-pool,
      snapshot-block: stacks-block-height
    })
    (var-set total-rate-adjustments snapshot-id)
    (var-set last-rate-update-block stacks-block-height)
    (ok clamped-rate)
  )
)

(define-read-only (get-current-rate (total-borrowed uint) (total-pool uint))
  (let ((utilization (calculate-utilization-rate total-borrowed total-pool)))
    (ok (apply-utilization-multiplier BASE_RATE utilization))
  )
)

(define-read-only (get-rate-snapshot (snapshot-id uint))
  (map-get? rate-snapshots snapshot-id)
)

(define-read-only (get-oracle-stats)
  (ok {
    total-adjustments: (var-get total-rate-adjustments),
    last-update: (var-get last-rate-update-block),
    base-rate: BASE_RATE,
    optimal-utilization: OPTIMAL_UTILIZATION
  })
)
