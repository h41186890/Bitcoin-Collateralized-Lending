(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_INSUFFICIENT_POOL (err u301))
(define-constant ERR_INVALID_CLAIM (err u302))
(define-constant ERR_ALREADY_CLAIMED (err u303))
(define-constant ERR_INVALID_AMOUNT (err u304))
(define-constant ERR_NO_CONTRIBUTION (err u305))

(define-constant INSURANCE_PREMIUM_RATE u2)
(define-constant MIN_POOL_BALANCE u10000)
(define-constant MAX_CLAIM_PERCENTAGE u80)

(define-data-var total-pool-balance uint u0)
(define-data-var total-shares uint u0)
(define-data-var total-premiums-collected uint u0)
(define-data-var total-claims-paid uint u0)

(define-map pool-contributors
  principal
  {
    shares: uint,
    contribution-amount: uint,
    join-block: uint
  }
)

(define-map insurance-claims
  uint
  {
    loan-id: uint,
    claimant: principal,
    claim-amount: uint,
    paid-amount: uint,
    claim-block: uint,
    status: (string-ascii 10)
  }
)

(define-data-var claim-counter uint u0)

(define-public (contribute-to-pool (amount uint))
  (let
    (
      (current-contribution (default-to {shares: u0, contribution-amount: u0, join-block: u0} (map-get? pool-contributors tx-sender)))
      (current-pool (var-get total-pool-balance))
      (new-shares (if (is-eq current-pool u0) amount (/ (* amount (var-get total-shares)) current-pool)))
    )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set pool-contributors tx-sender {
      shares: (+ (get shares current-contribution) new-shares),
      contribution-amount: (+ (get contribution-amount current-contribution) amount),
      join-block: (if (is-eq (get join-block current-contribution) u0) stacks-block-height (get join-block current-contribution))
    })
    (var-set total-pool-balance (+ current-pool amount))
    (var-set total-shares (+ (var-get total-shares) new-shares))
    (ok new-shares)
  )
)

(define-public (withdraw-from-pool (shares-to-redeem uint))
  (let
    (
      (contributor-info (unwrap! (map-get? pool-contributors tx-sender) ERR_NO_CONTRIBUTION))
      (user-shares (get shares contributor-info))
      (total-pool (var-get total-pool-balance))
      (total-pool-shares (var-get total-shares))
      (withdrawal-amount (/ (* shares-to-redeem total-pool) total-pool-shares))
    )
    (asserts! (> shares-to-redeem u0) ERR_INVALID_AMOUNT)
    (asserts! (<= shares-to-redeem user-shares) ERR_INVALID_AMOUNT)
    (asserts! (>= total-pool withdrawal-amount) ERR_INSUFFICIENT_POOL)
    (try! (as-contract (stx-transfer? withdrawal-amount tx-sender tx-sender)))
    (map-set pool-contributors tx-sender (merge contributor-info {
      shares: (- user-shares shares-to-redeem)
    }))
    (var-set total-pool-balance (- total-pool withdrawal-amount))
    (var-set total-shares (- total-pool-shares shares-to-redeem))
    (ok withdrawal-amount)
  )
)

(define-public (register-insurance-premium (loan-id uint) (loan-amount uint))
  (let
    (
      (premium-amount (/ (* loan-amount INSURANCE_PREMIUM_RATE) u100))
    )
    (asserts! (> premium-amount u0) ERR_INVALID_AMOUNT)
    (var-set total-pool-balance (+ (var-get total-pool-balance) premium-amount))
    (var-set total-premiums-collected (+ (var-get total-premiums-collected) premium-amount))
    (ok premium-amount)
  )
)

(define-public (process-insurance-claim (loan-id uint) (lender principal) (shortfall-amount uint))
  (let
    (
      (claim-id (+ (var-get claim-counter) u1))
      (current-pool (var-get total-pool-balance))
      (max-payout (/ (* shortfall-amount MAX_CLAIM_PERCENTAGE) u100))
      (actual-payout (if (>= current-pool max-payout) max-payout current-pool))
    )
    (asserts! (> shortfall-amount u0) ERR_INVALID_CLAIM)
    (asserts! (>= current-pool MIN_POOL_BALANCE) ERR_INSUFFICIENT_POOL)
    (try! (as-contract (stx-transfer? actual-payout tx-sender lender)))
    (map-set insurance-claims claim-id {
      loan-id: loan-id,
      claimant: lender,
      claim-amount: shortfall-amount,
      paid-amount: actual-payout,
      claim-block: stacks-block-height,
      status: "paid"
    })
    (var-set claim-counter claim-id)
    (var-set total-pool-balance (- current-pool actual-payout))
    (var-set total-claims-paid (+ (var-get total-claims-paid) actual-payout))
    (ok actual-payout)
  )
)

(define-read-only (get-pool-stats)
  (ok {
    total-balance: (var-get total-pool-balance),
    total-shares: (var-get total-shares),
    total-premiums: (var-get total-premiums-collected),
    total-claims: (var-get total-claims-paid)
  })
)

(define-read-only (get-contributor-info (contributor principal))
  (map-get? pool-contributors contributor)
)

(define-read-only (calculate-share-value (shares uint))
  (let ((total-pool-shares (var-get total-shares)))
    (if (> total-pool-shares u0)
      (ok (/ (* shares (var-get total-pool-balance)) total-pool-shares))
      (ok u0)
    )
  )
)

(define-read-only (get-claim-info (claim-id uint))
  (map-get? insurance-claims claim-id)
)
