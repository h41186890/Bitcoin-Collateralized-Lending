(define-constant ERR_REPUTATION_NOT_FOUND (err u200))
(define-constant ERR_INVALID_SCORE (err u201))

(define-constant MAX_REPUTATION_SCORE u1000)
(define-constant BASE_REPUTATION_SCORE u500)
(define-constant EXCELLENT_THRESHOLD u800)
(define-constant GOOD_THRESHOLD u600)
(define-constant POOR_THRESHOLD u300)

(define-map borrower-reputation
  principal
  {
    total-loans: uint,
    successful-repayments: uint,
    late-payments: uint,
    liquidations: uint,
    total-volume: uint,
    reputation-score: uint,
    last-updated: uint
  }
)

(define-private (initialize-reputation (borrower principal))
  (map-set borrower-reputation borrower {
    total-loans: u0,
    successful-repayments: u0,
    late-payments: u0,
    liquidations: u0,
    total-volume: u0,
    reputation-score: BASE_REPUTATION_SCORE,
    last-updated: stacks-block-height
  })
)

(define-private (calculate-reputation-score (reputation {total-loans: uint, successful-repayments: uint, late-payments: uint, liquidations: uint, total-volume: uint, reputation-score: uint, last-updated: uint}))
  (let
    (
      (total-completed (+ (get successful-repayments reputation) (get late-payments reputation) (get liquidations reputation)))
      (success-rate (if (> total-completed u0) (/ (* (get successful-repayments reputation) u100) total-completed) u100))
      (volume-bonus (if (> (/ (get total-volume reputation) u100000) u200) u200 (/ (get total-volume reputation) u100000)))
      (liquidation-penalty (* (get liquidations reputation) u150))
      (late-penalty (* (get late-payments reputation) u50))
      (total-penalty (+ liquidation-penalty late-penalty))
      (base-score (+ BASE_REPUTATION_SCORE (/ (* success-rate u3) u1)))
      (adjusted-score (if (> (+ base-score volume-bonus) total-penalty) 
                       (- (+ base-score volume-bonus) total-penalty) 
                       u0))
    )
    (if (> adjusted-score MAX_REPUTATION_SCORE) MAX_REPUTATION_SCORE adjusted-score)
  )
)

(define-public (update-reputation-loan-created (borrower principal) (loan-amount uint))
  (let
    (
      (current-rep (default-to {
        total-loans: u0,
        successful-repayments: u0,
        late-payments: u0,
        liquidations: u0,
        total-volume: u0,
        reputation-score: BASE_REPUTATION_SCORE,
        last-updated: u0
      } (map-get? borrower-reputation borrower)))
      (updated-rep (merge current-rep {
        total-loans: (+ (get total-loans current-rep) u1),
        total-volume: (+ (get total-volume current-rep) loan-amount),
        last-updated: stacks-block-height
      }))
    )
    (map-set borrower-reputation borrower (merge updated-rep {
      reputation-score: (calculate-reputation-score updated-rep)
    }))
    (ok true)
  )
)

(define-public (update-reputation-loan-repaid (borrower principal) (was-late bool))
  (let
    (
      (current-rep (unwrap! (map-get? borrower-reputation borrower) ERR_REPUTATION_NOT_FOUND))
      (updated-rep (if was-late
        (merge current-rep {
          late-payments: (+ (get late-payments current-rep) u1),
          last-updated: stacks-block-height
        })
        (merge current-rep {
          successful-repayments: (+ (get successful-repayments current-rep) u1),
          last-updated: stacks-block-height
        })
      ))
    )
    (map-set borrower-reputation borrower (merge updated-rep {
      reputation-score: (calculate-reputation-score updated-rep)
    }))
    (ok true)
  )
)

(define-public (update-reputation-liquidated (borrower principal))
  (let
    (
      (current-rep (unwrap! (map-get? borrower-reputation borrower) ERR_REPUTATION_NOT_FOUND))
      (updated-rep (merge current-rep {
        liquidations: (+ (get liquidations current-rep) u1),
        last-updated: stacks-block-height
      }))
    )
    (map-set borrower-reputation borrower (merge updated-rep {
      reputation-score: (calculate-reputation-score updated-rep)
    }))
    (ok true)
  )
)

(define-read-only (get-borrower-reputation (borrower principal))
  (map-get? borrower-reputation borrower)
)

(define-read-only (calculate-interest-rate-modifier (borrower principal))
  (match (map-get? borrower-reputation borrower)
    reputation
    (let ((score (get reputation-score reputation)))
      (if (>= score EXCELLENT_THRESHOLD)
        u75
        (if (>= score GOOD_THRESHOLD)
          u90
          (if (<= score POOR_THRESHOLD)
            u125
            u100
          )
        )
      )
    )
    u100
  )
)

(define-read-only (get-adjusted-interest-rate (borrower principal) (base-rate uint))
  (let ((modifier (calculate-interest-rate-modifier borrower)))
    (/ (* base-rate modifier) u100)
  )
)
