(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_LOAN_NOT_FOUND (err u101))
(define-constant ERR_INSUFFICIENT_COLLATERAL (err u102))
(define-constant ERR_LOAN_ALREADY_EXISTS (err u103))
(define-constant ERR_LOAN_NOT_ACTIVE (err u104))
(define-constant ERR_PAYMENT_FAILED (err u105))
(define-constant ERR_COLLATERAL_INSUFFICIENT (err u106))
(define-constant ERR_LOAN_OVERDUE (err u107))
(define-constant ERR_INVALID_AMOUNT (err u108))
(define-constant ERR_TRANSFER_FAILED (err u109))

(define-constant COLLATERAL_RATIO u150)
(define-constant LIQUIDATION_THRESHOLD u120)
(define-constant INTEREST_RATE u5)
(define-constant LOAN_DURATION u144)

(define-data-var loan-counter uint u0)
(define-data-var total-pool-balance uint u0)

(define-map loans
  uint
  {
    borrower: principal,
    collateral-amount: uint,
    loan-amount: uint,
    interest-rate: uint,
    start-block: uint,
    due-block: uint,
    status: (string-ascii 20),
    repaid-amount: uint
  }
)

(define-map user-loans principal (list 50 uint))

(define-map collateral-deposits
  uint
  {
    btc-txid: (buff 32),
    btc-amount: uint,
    depositor: principal,
    confirmed: bool
  }
)

(define-public (deposit-to-pool (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set total-pool-balance (+ (var-get total-pool-balance) amount))
    (ok amount)
  )
)

(define-public (create-loan (collateral-btc-amount uint) (requested-loan-amount uint) (btc-txid (buff 32)))
  (let
    (
      (loan-id (+ (var-get loan-counter) u1))
      (required-collateral (* requested-loan-amount COLLATERAL_RATIO))
      (collateral-value-stx (* collateral-btc-amount u100))
      (interest-amount (/ (* requested-loan-amount INTEREST_RATE) u100))
      (total-repayment (+ requested-loan-amount interest-amount))
      (current-block stacks-block-height)
      (due-block (+ current-block LOAN_DURATION))
      (current-user-loans (default-to (list) (map-get? user-loans tx-sender)))
    )
    (asserts! (> collateral-btc-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> requested-loan-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= collateral-value-stx required-collateral) ERR_INSUFFICIENT_COLLATERAL)
    (asserts! (>= (var-get total-pool-balance) requested-loan-amount) ERR_COLLATERAL_INSUFFICIENT)
    
    (map-set collateral-deposits loan-id {
      btc-txid: btc-txid,
      btc-amount: collateral-btc-amount,
      depositor: tx-sender,
      confirmed: false
    })
    
    (map-set loans loan-id {
      borrower: tx-sender,
      collateral-amount: collateral-btc-amount,
      loan-amount: requested-loan-amount,
      interest-rate: INTEREST_RATE,
      start-block: current-block,
      due-block: due-block,
      status: "pending",
      repaid-amount: u0
    })
    
    (map-set user-loans tx-sender (unwrap! (as-max-len? (append current-user-loans loan-id) u50) ERR_LOAN_ALREADY_EXISTS))
    (var-set loan-counter loan-id)
    (ok loan-id)
  )
)

(define-public (approve-loan (loan-id uint))
  (let
    (
      (loan (unwrap! (map-get? loans loan-id) ERR_LOAN_NOT_FOUND))
      (loan-amount (get loan-amount loan))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status loan) "pending") ERR_LOAN_NOT_ACTIVE)
    (asserts! (>= (var-get total-pool-balance) loan-amount) ERR_COLLATERAL_INSUFFICIENT)
    
    (try! (as-contract (stx-transfer? loan-amount tx-sender (get borrower loan))))
    (var-set total-pool-balance (- (var-get total-pool-balance) loan-amount))
    
    (map-set loans loan-id (merge loan { status: "active" }))
    (map-set collateral-deposits loan-id 
      (merge (unwrap! (map-get? collateral-deposits loan-id) ERR_LOAN_NOT_FOUND) { confirmed: true }))
    (ok true)
  )
)

(define-public (make-payment (loan-id uint) (payment-amount uint))
  (let
    (
      (loan (unwrap! (map-get? loans loan-id) ERR_LOAN_NOT_FOUND))
      (interest-amount (/ (* (get loan-amount loan) INTEREST_RATE) u100))
      (total-due (+ (get loan-amount loan) interest-amount))
      (current-repaid (get repaid-amount loan))
      (new-repaid-amount (+ current-repaid payment-amount))
    )
    (asserts! (is-eq tx-sender (get borrower loan)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status loan) "active") ERR_LOAN_NOT_ACTIVE)
    (asserts! (> payment-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= new-repaid-amount total-due) ERR_INVALID_AMOUNT)
    
    (try! (stx-transfer? payment-amount tx-sender (as-contract tx-sender)))
    (var-set total-pool-balance (+ (var-get total-pool-balance) payment-amount))
    
    (if (>= new-repaid-amount total-due)
      (map-set loans loan-id (merge loan { 
        repaid-amount: new-repaid-amount,
        status: "repaid"
      }))
      (map-set loans loan-id (merge loan { 
        repaid-amount: new-repaid-amount
      }))
    )
    (ok new-repaid-amount)
  )
)

(define-public (liquidate-loan (loan-id uint))
  (let
    (
      (loan (unwrap! (map-get? loans loan-id) ERR_LOAN_NOT_FOUND))
      (collateral-info (unwrap! (map-get? collateral-deposits loan-id) ERR_LOAN_NOT_FOUND))
      (interest-amount (/ (* (get loan-amount loan) INTEREST_RATE) u100))
      (total-due (+ (get loan-amount loan) interest-amount))
      (collateral-value (* (get collateral-amount loan) u100))
      (current-ratio (/ (* collateral-value u100) total-due))
    )
    (asserts! (is-eq (get status loan) "active") ERR_LOAN_NOT_ACTIVE)
    (asserts! (or 
      (> stacks-block-height (get due-block loan))
      (< current-ratio LIQUIDATION_THRESHOLD)
    ) ERR_LOAN_NOT_ACTIVE)
    
    (map-set loans loan-id (merge loan { status: "liquidated" }))
    (ok true)
  )
)

(define-public (withdraw-from-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= (var-get total-pool-balance) amount) ERR_COLLATERAL_INSUFFICIENT)
    
    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT_OWNER)))
    (var-set total-pool-balance (- (var-get total-pool-balance) amount))
    (ok amount)
  )
)

(define-read-only (get-loan (loan-id uint))
  (map-get? loans loan-id)
)

(define-read-only (get-user-loans (user principal))
  (map-get? user-loans user)
)

(define-read-only (get-collateral-info (loan-id uint))
  (map-get? collateral-deposits loan-id)
)

(define-read-only (get-pool-balance)
  (var-get total-pool-balance)
)

(define-read-only (get-loan-counter)
  (var-get loan-counter)
)

(define-read-only (calculate-loan-status (loan-id uint))
  (match (map-get? loans loan-id)
    loan
    (let
      (
        (interest-amount (/ (* (get loan-amount loan) INTEREST_RATE) u100))
        (total-due (+ (get loan-amount loan) interest-amount))
        (remaining-balance (- total-due (get repaid-amount loan)))
        (is-overdue (> stacks-block-height (get due-block loan)))
        (collateral-value (* (get collateral-amount loan) u100))
        (health-ratio (if (> total-due u0) (/ (* collateral-value u100) total-due) u0))
      )
      (ok {
        total-due: total-due,
        remaining-balance: remaining-balance,
        is-overdue: is-overdue,
        health-ratio: health-ratio,
        blocks-until-due: (if (> (get due-block loan) stacks-block-height) 
                            (- (get due-block loan) stacks-block-height) 
                            u0)
      })
    )
    ERR_LOAN_NOT_FOUND
  )
)

(define-read-only (get-required-collateral (loan-amount uint))
  (/ (* loan-amount COLLATERAL_RATIO) u100)
)

(define-read-only (calculate-interest (loan-amount uint))
  (/ (* loan-amount INTEREST_RATE) u100)
)

(define-map analytics-data
  (string-ascii 20)
  uint
)

(define-map monthly-stats
  uint
  {
    loans-created: uint,
    loans-approved: uint,
    loans-repaid: uint,
    loans-liquidated: uint,
    total-volume: uint,
    total-interest: uint
  }
)

(define-data-var current-month uint u0)

(define-private (get-month-key)
  (/ stacks-block-height u4320)
)

(define-private (update-analytics (key (string-ascii 20)) (increment uint))
  (let
    (
      (current-value (default-to u0 (map-get? analytics-data key)))
    )
    (map-set analytics-data key (+ current-value increment))
  )
)

(define-private (update-monthly-stats (stat-type (string-ascii 20)) (amount uint))
  (let
    (
      (month-key (get-month-key))
      (current-stats (default-to {
        loans-created: u0,
        loans-approved: u0,
        loans-repaid: u0,
        loans-liquidated: u0,
        total-volume: u0,
        total-interest: u0
      } (map-get? monthly-stats month-key)))
    )
    (if (is-eq stat-type "created")
      (map-set monthly-stats month-key (merge current-stats { 
        loans-created: (+ (get loans-created current-stats) u1),
        total-volume: (+ (get total-volume current-stats) amount)
      }))
      (if (is-eq stat-type "approved")
        (map-set monthly-stats month-key (merge current-stats { 
          loans-approved: (+ (get loans-approved current-stats) u1)
        }))
        (if (is-eq stat-type "repaid")
          (map-set monthly-stats month-key (merge current-stats { 
            loans-repaid: (+ (get loans-repaid current-stats) u1),
            total-interest: (+ (get total-interest current-stats) amount)
          }))
          (if (is-eq stat-type "liquidated")
            (map-set monthly-stats month-key (merge current-stats { 
              loans-liquidated: (+ (get loans-liquidated current-stats) u1)
            }))
            true
          )
        )
      )
    )
  )
)

(define-read-only (get-analytics-metric (key (string-ascii 20)))
  (default-to u0 (map-get? analytics-data key))
)

(define-read-only (get-monthly-stats (month uint))
  (map-get? monthly-stats month)
)

(define-read-only (get-current-month-stats)
  (get-monthly-stats (get-month-key))
)

(define-read-only (get-pool-utilization)
  (let
    (
      (total-loans (get-analytics-metric "total-loans"))
      (pool-balance (var-get total-pool-balance))
    )
    (if (> pool-balance u0)
      (/ (* total-loans u100) (+ total-loans pool-balance))
      u0
    )
  )
)

(define-read-only (calculate-success-rate)
  (let
    (
      (total-repaid (get-analytics-metric "loans-repaid"))
      (total-liquidated (get-analytics-metric "loans-liquidated"))
      (total-closed (+ total-repaid total-liquidated))
    )
    (if (> total-closed u0)
      (/ (* total-repaid u100) total-closed)
      u100
    )
  )
)

(define-constant ERR_EXTENSION_NOT_ALLOWED (err u110))
(define-constant ERR_LOAN_OVERDUE_NO_EXTENSION (err u111))
(define-constant ERR_MAX_EXTENSIONS_REACHED (err u112))

(define-constant EXTENSION_FEE_RATE u3)
(define-constant EXTENSION_DURATION u144)
(define-constant MAX_EXTENSIONS u3)

(define-map loan-extensions
  uint
  {
    extensions-count: uint,
    total-extension-fees: uint,
    last-extension-block: uint
  }
)

(define-public (extend-loan (loan-id uint))
  (let
    (
      (loan (unwrap! (map-get? loans loan-id) ERR_LOAN_NOT_FOUND))
      (extension-info (default-to {
        extensions-count: u0,
        total-extension-fees: u0,
        last-extension-block: u0
      } (map-get? loan-extensions loan-id)))
      (extension-fee (/ (* (get loan-amount loan) EXTENSION_FEE_RATE) u100))
      (new-due-block (+ (get due-block loan) EXTENSION_DURATION))
      (current-extensions (get extensions-count extension-info))
    )
    (asserts! (is-eq tx-sender (get borrower loan)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status loan) "active") ERR_LOAN_NOT_ACTIVE)
    (asserts! (<= stacks-block-height (get due-block loan)) ERR_LOAN_OVERDUE_NO_EXTENSION)
    (asserts! (< current-extensions MAX_EXTENSIONS) ERR_MAX_EXTENSIONS_REACHED)
    
    (try! (stx-transfer? extension-fee tx-sender (as-contract tx-sender)))
    
    (map-set loans loan-id (merge loan { due-block: new-due-block }))
    (map-set loan-extensions loan-id {
      extensions-count: (+ current-extensions u1),
      total-extension-fees: (+ (get total-extension-fees extension-info) extension-fee),
      last-extension-block: stacks-block-height
    })
    
    (var-set total-pool-balance (+ (var-get total-pool-balance) extension-fee))
    (ok {
      new-due-block: new-due-block,
      extension-fee: extension-fee,
      extensions-remaining: (- MAX_EXTENSIONS (+ current-extensions u1))
    })
  )
)

(define-read-only (get-extension-info (loan-id uint))
  (map-get? loan-extensions loan-id)
)

(define-read-only (calculate-extension-cost (loan-id uint))
  (match (map-get? loans loan-id)
    loan (ok (/ (* (get loan-amount loan) EXTENSION_FEE_RATE) u100))
    ERR_LOAN_NOT_FOUND
  )
)

(define-read-only (can-extend-loan (loan-id uint))
  (match (map-get? loans loan-id)
    loan
    (let
      (
        (extension-info (default-to {
          extensions-count: u0,
          total-extension-fees: u0,
          last-extension-block: u0
        } (map-get? loan-extensions loan-id)))
      )
      (and
        (is-eq (get status loan) "active")
        (<= stacks-block-height (get due-block loan))
        (< (get extensions-count extension-info) MAX_EXTENSIONS)
      )
    )
    false
  )
)