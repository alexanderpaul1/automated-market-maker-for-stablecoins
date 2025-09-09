
;; Price Stabilizer Smart Contract
;; Monitors price deviations and implements stabilization mechanisms
;; Maintains stablecoin pegs through automated interventions

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-STABILIZER-PAUSED (err u201))
(define-constant ERR-INSUFFICIENT-FUNDS (err u202))
(define-constant ERR-INVALID-PRICE (err u203))
(define-constant ERR-PRICE-WITHIN-TOLERANCE (err u204))
(define-constant ERR-INVALID-TOLERANCE (err u205))
(define-constant ERR-TOKEN-NOT-SUPPORTED (err u206))
(define-constant ERR-REBALANCE-TOO-SOON (err u207))
(define-constant ERR-ALREADY-INITIALIZED (err u208))
(define-constant ERR-NOT-INITIALIZED (err u209))
(define-constant ERR-INVALID-AMOUNT (err u210))

(define-constant CONTRACT-OWNER tx-sender)
(define-constant PRICE-PRECISION u1000000) ;; 6 decimal places
(define-constant DEFAULT-TOLERANCE u5000) ;; 0.5% = 5000/1000000
(define-constant MIN-REBALANCE-INTERVAL u144) ;; ~24 hours in blocks
(define-constant MAX-TOLERANCE u50000) ;; 5%
(define-constant STABILITY-FEE-RATE u100) ;; 0.01%

;; Data Variables
(define-data-var stabilizer-paused bool false)
(define-data-var price-tolerance uint DEFAULT-TOLERANCE)
(define-data-var total-interventions uint u0)
(define-data-var last-rebalance-height uint u0)
(define-data-var stabilizer-initialized bool false)
(define-data-var emergency-mode bool false)

;; Data Maps
(define-map supported-tokens
  { token: principal }
  {
    target-price: uint,
    current-price: uint,
    last-update: uint,
    deviation-threshold: uint,
    stability-fund: uint
  }
)

(define-map price-history
  { token: principal, block: uint }
  {
    price: uint,
    deviation: int,
    action-taken: (string-ascii 20)
  }
)

(define-map rebalance-operations
  { operation-id: uint }
  {
    token: principal,
    action-type: (string-ascii 20),
    amount: uint,
    price-before: uint,
    price-after: uint,
    block-height: uint,
    success: bool
  }
)

(define-map stability-metrics
  { token: principal }
  {
    total-rebalances: uint,
    total-volume-stabilized: uint,
    average-deviation: uint,
    max-deviation: uint,
    uptime-percentage: uint
  }
)

(define-map user-deposits
  { user: principal, token: principal }
  {
    amount: uint,
    deposit-height: uint,
    rewards-earned: uint
  }
)

;; Private variable for operation counter
(define-data-var operation-counter uint u0)

;; Public Functions

;; Initialize the price stabilizer system
(define-public (initialize-stabilizer)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get stabilizer-initialized)) ERR-ALREADY-INITIALIZED)
    
    (var-set stabilizer-initialized true)
    (var-set last-rebalance-height block-height)
    
    (ok true)
  )
)

;; Add a new supported token with target price
(define-public (add-supported-token (token principal) (target-price uint) (deviation-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (var-get stabilizer-initialized) ERR-NOT-INITIALIZED)
    (asserts! (> target-price u0) ERR-INVALID-PRICE)
    (asserts! (<= deviation-threshold MAX-TOLERANCE) ERR-INVALID-TOLERANCE)
    
    (map-set supported-tokens
      { token: token }
      {
        target-price: target-price,
        current-price: target-price,
        last-update: block-height,
        deviation-threshold: deviation-threshold,
        stability-fund: u0
      }
    )
    
    ;; Initialize metrics
    (map-set stability-metrics
      { token: token }
      {
        total-rebalances: u0,
        total-volume-stabilized: u0,
        average-deviation: u0,
        max-deviation: u0,
        uptime-percentage: u10000 ;; 100%
      }
    )
    
    (ok true)
  )
)

;; Update current price for a token (would be called by oracle)
(define-public (update-price (token principal) (new-price uint))
  (begin
    (asserts! (not (var-get stabilizer-paused)) ERR-STABILIZER-PAUSED)
    (asserts! (> new-price u0) ERR-INVALID-PRICE)
    
    (let (
      (token-data (unwrap! (map-get? supported-tokens { token: token }) ERR-TOKEN-NOT-SUPPORTED))
      (target-price (get target-price token-data))
      (deviation (- (to-int new-price) (to-int target-price)))
      (abs-deviation (if (>= deviation 0) (to-uint deviation) (to-uint (- deviation))))
      (deviation-percentage (/ (* abs-deviation PRICE-PRECISION) target-price))
    )
      ;; Update token data
      (map-set supported-tokens
        { token: token }
        (merge token-data {
          current-price: new-price,
          last-update: block-height
        })
      )
      
      ;; Record price history
      (map-set price-history
        { token: token, block: block-height }
        {
          price: new-price,
          deviation: deviation,
          action-taken: "price-update"
        }
      )
      
      ;; Update metrics
      (let (
        (current-metrics (unwrap! (map-get? stability-metrics { token: token }) ERR-TOKEN-NOT-SUPPORTED))
      )
        (map-set stability-metrics
          { token: token }
          (merge current-metrics {
            max-deviation: (if (> abs-deviation (get max-deviation current-metrics)) abs-deviation (get max-deviation current-metrics))
          })
        )
      )
      
      (ok { deviation: deviation, deviation-percentage: deviation-percentage })
    )
  )
)

;; Check if price deviation requires intervention
(define-public (check-price-deviation (token principal))
  (begin
    (asserts! (var-get stabilizer-initialized) ERR-NOT-INITIALIZED)
    
    (let (
      (token-data (unwrap! (map-get? supported-tokens { token: token }) ERR-TOKEN-NOT-SUPPORTED))
      (current-price (get current-price token-data))
      (target-price (get target-price token-data))
      (deviation-threshold (get deviation-threshold token-data))
      
      (deviation (- (to-int current-price) (to-int target-price)))
      (abs-deviation (if (>= deviation 0) (to-uint deviation) (to-uint (- deviation))))
      (deviation-percentage (/ (* abs-deviation PRICE-PRECISION) target-price))
    )
      (if (> deviation-percentage deviation-threshold)
        (ok {
          requires-intervention: true,
          deviation: deviation,
          deviation-percentage: deviation-percentage,
          recommended-action: (if (> deviation 0) "sell-pressure" "buy-pressure")
        })
        (ok {
          requires-intervention: false,
          deviation: deviation,
          deviation-percentage: deviation-percentage,
          recommended-action: "no-action"
        })
      )
    )
  )
)

;; Trigger rebalancing operation
(define-public (trigger-rebalance (token principal) (intervention-amount uint))
  (begin
    (asserts! (not (var-get stabilizer-paused)) ERR-STABILIZER-PAUSED)
    (asserts! (var-get stabilizer-initialized) ERR-NOT-INITIALIZED)
    (asserts! (> intervention-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= block-height (+ (var-get last-rebalance-height) MIN-REBALANCE-INTERVAL)) ERR-REBALANCE-TOO-SOON)
    
    (let (
      (token-data (unwrap! (map-get? supported-tokens { token: token }) ERR-TOKEN-NOT-SUPPORTED))
      (current-price (get current-price token-data))
      (target-price (get target-price token-data))
      (stability-fund (get stability-fund token-data))
      
      (deviation (- (to-int current-price) (to-int target-price)))
      (abs-deviation (if (>= deviation 0) (to-uint deviation) (to-uint (- deviation))))
      (deviation-percentage (/ (* abs-deviation PRICE-PRECISION) target-price))
      
      (operation-id (var-get operation-counter))
    )
      (asserts! (> deviation-percentage (get deviation-threshold token-data)) ERR-PRICE-WITHIN-TOLERANCE)
      (asserts! (>= stability-fund intervention-amount) ERR-INSUFFICIENT-FUNDS)
      
      ;; Determine action type
      (let (
        (action-type (if (> deviation 0) "sell-intervention" "buy-intervention"))
        (estimated-price-after (if (> deviation 0)
          (- current-price (/ (* intervention-amount current-price) (* stability-fund u2)))
          (+ current-price (/ (* intervention-amount current-price) (* stability-fund u2)))))
      )
        ;; Record the operation
        (map-set rebalance-operations
          { operation-id: operation-id }
          {
            token: token,
            action-type: action-type,
            amount: intervention-amount,
            price-before: current-price,
            price-after: estimated-price-after,
            block-height: block-height,
            success: true
          }
        )
        
        ;; Update stability fund
        (map-set supported-tokens
          { token: token }
          (merge token-data {
            stability-fund: (- stability-fund intervention-amount),
            current-price: estimated-price-after
          })
        )
        
        ;; Update metrics
        (let (
          (current-metrics (unwrap-panic (map-get? stability-metrics { token: token })))
        )
          (map-set stability-metrics
            { token: token }
            (merge current-metrics {
              total-rebalances: (+ (get total-rebalances current-metrics) u1),
              total-volume-stabilized: (+ (get total-volume-stabilized current-metrics) intervention-amount)
            })
          )
        )
        
        ;; Update counters
        (var-set operation-counter (+ operation-id u1))
        (var-set total-interventions (+ (var-get total-interventions) u1))
        (var-set last-rebalance-height block-height)
        
        (ok {
          operation-id: operation-id,
          action-taken: action-type,
          amount-used: intervention-amount,
          price-impact: (- current-price estimated-price-after)
        })
      )
    )
  )
)

;; Deposit funds to stability pool
(define-public (deposit-stability-fund (token principal) (amount uint))
  (begin
    (asserts! (not (var-get stabilizer-paused)) ERR-STABILIZER-PAUSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (let (
      (token-data (unwrap! (map-get? supported-tokens { token: token }) ERR-TOKEN-NOT-SUPPORTED))
      (current-user-deposit (default-to 
        { amount: u0, deposit-height: u0, rewards-earned: u0 }
        (map-get? user-deposits { user: tx-sender, token: token })
      ))
    )
      ;; Update token stability fund
      (map-set supported-tokens
        { token: token }
        (merge token-data {
          stability-fund: (+ (get stability-fund token-data) amount)
        })
      )
      
      ;; Update user deposit
      (map-set user-deposits
        { user: tx-sender, token: token }
        {
          amount: (+ (get amount current-user-deposit) amount),
          deposit-height: block-height,
          rewards-earned: (get rewards-earned current-user-deposit)
        }
      )
      
      (ok amount)
    )
  )
)

;; Withdraw from stability fund (with restrictions)
(define-public (withdraw-stability-fund (token principal) (amount uint))
  (begin
    (asserts! (not (var-get stabilizer-paused)) ERR-STABILIZER-PAUSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (let (
      (token-data (unwrap! (map-get? supported-tokens { token: token }) ERR-TOKEN-NOT-SUPPORTED))
      (user-deposit (unwrap! (map-get? user-deposits { user: tx-sender, token: token }) ERR-INSUFFICIENT-FUNDS))
      (user-amount (get amount user-deposit))
      (stability-fund (get stability-fund token-data))
    )
      (asserts! (>= user-amount amount) ERR-INSUFFICIENT-FUNDS)
      (asserts! (>= stability-fund amount) ERR-INSUFFICIENT-FUNDS)
      
      ;; Calculate withdrawal fee
      (let (
        (withdrawal-fee (/ (* amount STABILITY-FEE-RATE) u10000))
        (net-withdrawal (- amount withdrawal-fee))
      )
        ;; Update token stability fund
        (map-set supported-tokens
          { token: token }
          (merge token-data {
            stability-fund: (- stability-fund amount)
          })
        )
        
        ;; Update user deposit
        (map-set user-deposits
          { user: tx-sender, token: token }
          (merge user-deposit {
            amount: (- user-amount amount)
          })
        )
        
        (ok { withdrawn: net-withdrawal, fee: withdrawal-fee })
      )
    )
  )
)

;; Admin function to set price tolerance
(define-public (set-price-tolerance (new-tolerance uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-tolerance MAX-TOLERANCE) ERR-INVALID-TOLERANCE)
    (var-set price-tolerance new-tolerance)
    (ok true)
  )
)

;; Admin function to pause stabilizer
(define-public (pause-stabilizer)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set stabilizer-paused true)
    (ok true)
  )
)

;; Admin function to unpause stabilizer
(define-public (unpause-stabilizer)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set stabilizer-paused false)
    (ok true)
  )
)

;; Emergency stop function
(define-public (emergency-stop)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set emergency-mode true)
    (var-set stabilizer-paused true)
    (ok true)
  )
)

;; Read-only functions

;; Get token information
(define-read-only (get-token-info (token principal))
  (map-get? supported-tokens { token: token })
)

;; Get stability metrics
(define-read-only (get-stability-metrics (token principal))
  (map-get? stability-metrics { token: token })
)

;; Get user deposit information
(define-read-only (get-user-deposit (user principal) (token principal))
  (map-get? user-deposits { user: user, token: token })
)

;; Get rebalance operation details
(define-read-only (get-rebalance-operation (operation-id uint))
  (map-get? rebalance-operations { operation-id: operation-id })
)

;; Get price history
(define-read-only (get-price-history (token principal) (target-block uint))
  (map-get? price-history { token: token, block: target-block })
)

;; Check if stabilizer is paused
(define-read-only (is-stabilizer-paused)
  (var-get stabilizer-paused)
)

;; Get current price tolerance
(define-read-only (get-price-tolerance)
  (var-get price-tolerance)
)

;; Get total interventions count
(define-read-only (get-total-interventions)
  (var-get total-interventions)
)

;; Get last rebalance height
(define-read-only (get-last-rebalance-height)
  (var-get last-rebalance-height)
)

;; Check if emergency mode is active
(define-read-only (is-emergency-mode)
  (var-get emergency-mode)
)

;; Check if stabilizer is initialized
(define-read-only (is-stabilizer-initialized)
  (var-get stabilizer-initialized)
)

;; Calculate potential intervention amount
(define-read-only (calculate-intervention-amount (token principal) (target-deviation uint))
  (let (
    (token-data (unwrap! (map-get? supported-tokens { token: token }) ERR-TOKEN-NOT-SUPPORTED))
    (current-price (get current-price token-data))
    (target-price (get target-price token-data))
    (stability-fund (get stability-fund token-data))
    
    (current-deviation (- (to-int current-price) (to-int target-price)))
    (abs-current-deviation (if (>= current-deviation 0) (to-uint current-deviation) (to-uint (- current-deviation))))
  )
    (if (> abs-current-deviation target-deviation)
      (let (
        (excess-deviation (- abs-current-deviation target-deviation))
        (intervention-ratio (/ (* excess-deviation PRICE-PRECISION) current-price))
        (suggested-amount (/ (* stability-fund intervention-ratio) PRICE-PRECISION))
      )
        (ok {
          suggested-amount: suggested-amount,
          max-available: stability-fund,
          current-deviation: current-deviation,
          intervention-needed: true
        })
      )
      (ok {
        suggested-amount: u0,
        max-available: stability-fund,
        current-deviation: current-deviation,
        intervention-needed: false
      })
    )
  )
)

