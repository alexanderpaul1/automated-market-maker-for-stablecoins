
;; AMM Pool Smart Contract
;; Manages liquidity pools for stablecoin pairs with minimal slippage
;; Implements fee collection and liquidity provider rewards

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-POOL-PAUSED (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE (err u102))
(define-constant ERR-INSUFFICIENT-LIQUIDITY (err u103))
(define-constant ERR-SLIPPAGE-TOO-HIGH (err u104))
(define-constant ERR-INVALID-AMOUNT (err u105))
(define-constant ERR-POOL-NOT-FOUND (err u106))
(define-constant ERR-MIN-LIQUIDITY-NOT-MET (err u107))
(define-constant ERR-ALREADY-INITIALIZED (err u108))
(define-constant ERR-NOT-INITIALIZED (err u109))
(define-constant ERR-INVALID-FEE-RATE (err u110))

(define-constant CONTRACT-OWNER tx-sender)
(define-constant FEE-DENOMINATOR u10000) ;; 0.3% = 30/10000
(define-constant MIN-LIQUIDITY u1000)
(define-constant MAX-FEE-RATE u500) ;; 5%

;; Data Variables
(define-data-var pool-paused bool false)
(define-data-var fee-rate uint u30) ;; 0.3% default
(define-data-var total-fees-collected uint u0)
(define-data-var pool-initialized bool false)

;; Data Maps
(define-map pools
  { token-a: principal, token-b: principal }
  {
    reserve-a: uint,
    reserve-b: uint,
    total-liquidity: uint,
    last-price: uint,
    created-at: uint
  }
)

(define-map user-liquidity
  { user: principal, token-a: principal, token-b: principal }
  {
    amount: uint,
    last-deposit: uint,
    rewards-earned: uint
  }
)

(define-map fee-collection
  { token: principal }
  { accumulated-fees: uint }
)

;; Public Functions

;; Initialize the AMM pool with initial liquidity
(define-public (initialize-pool (token-a principal) (token-b principal) (amount-a uint) (amount-b uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get pool-initialized)) ERR-ALREADY-INITIALIZED)
    (asserts! (> amount-a u0) ERR-INVALID-AMOUNT)
    (asserts! (> amount-b u0) ERR-INVALID-AMOUNT)
    (asserts! (>= amount-a MIN-LIQUIDITY) ERR-MIN-LIQUIDITY-NOT-MET)
    (asserts! (>= amount-b MIN-LIQUIDITY) ERR-MIN-LIQUIDITY-NOT-MET)
    
    (let (
      (initial-liquidity (* amount-a amount-b))
      (initial-price (/ (* amount-b u1000000) amount-a))
    )
      ;; Create the pool
      (map-set pools
        { token-a: token-a, token-b: token-b }
        {
          reserve-a: amount-a,
          reserve-b: amount-b,
          total-liquidity: initial-liquidity,
          last-price: initial-price,
          created-at: block-height
        }
      )
      
      ;; Set initial liquidity for owner
      (map-set user-liquidity
        { user: tx-sender, token-a: token-a, token-b: token-b }
        {
          amount: initial-liquidity,
          last-deposit: block-height,
          rewards-earned: u0
        }
      )
      
      (var-set pool-initialized true)
      (ok initial-liquidity)
    )
  )
)

;; Add liquidity to existing pool
(define-public (add-liquidity (token-a principal) (token-b principal) (amount-a uint) (amount-b uint) (min-liquidity uint))
  (begin
    (asserts! (var-get pool-initialized) ERR-NOT-INITIALIZED)
    (asserts! (not (var-get pool-paused)) ERR-POOL-PAUSED)
    (asserts! (> amount-a u0) ERR-INVALID-AMOUNT)
    (asserts! (> amount-b u0) ERR-INVALID-AMOUNT)
    
    (let (
      (pool-data (unwrap! (map-get? pools { token-a: token-a, token-b: token-b }) ERR-POOL-NOT-FOUND))
      (reserve-a (get reserve-a pool-data))
      (reserve-b (get reserve-b pool-data))
      (total-liquidity (get total-liquidity pool-data))
      
      ;; Calculate optimal amounts based on current ratio
      (optimal-amount-b (/ (* amount-a reserve-b) reserve-a))
      (optimal-amount-a (/ (* amount-b reserve-a) reserve-b))
      
      ;; Use the smaller ratio to maintain balance
      (final-amount-a (if (<= optimal-amount-a amount-a) optimal-amount-a amount-a))
      (final-amount-b (if (<= optimal-amount-b amount-b) optimal-amount-b amount-b))
      
      ;; Calculate liquidity tokens to mint
      (liquidity-minted (/ (* final-amount-a total-liquidity) reserve-a))
      
      ;; Get current user liquidity
      (current-user-liquidity (default-to 
        { amount: u0, last-deposit: u0, rewards-earned: u0 }
        (map-get? user-liquidity { user: tx-sender, token-a: token-a, token-b: token-b })
      ))
    )
      (asserts! (>= liquidity-minted min-liquidity) ERR-MIN-LIQUIDITY-NOT-MET)
      
      ;; Update pool reserves
      (map-set pools
        { token-a: token-a, token-b: token-b }
        (merge pool-data {
          reserve-a: (+ reserve-a final-amount-a),
          reserve-b: (+ reserve-b final-amount-b),
          total-liquidity: (+ total-liquidity liquidity-minted)
        })
      )
      
      ;; Update user liquidity
      (map-set user-liquidity
        { user: tx-sender, token-a: token-a, token-b: token-b }
        {
          amount: (+ (get amount current-user-liquidity) liquidity-minted),
          last-deposit: block-height,
          rewards-earned: (get rewards-earned current-user-liquidity)
        }
      )
      
      (ok { liquidity-minted: liquidity-minted, amount-a-used: final-amount-a, amount-b-used: final-amount-b })
    )
  )
)

;; Remove liquidity from pool
(define-public (remove-liquidity (token-a principal) (token-b principal) (liquidity-amount uint) (min-amount-a uint) (min-amount-b uint))
  (begin
    (asserts! (var-get pool-initialized) ERR-NOT-INITIALIZED)
    (asserts! (not (var-get pool-paused)) ERR-POOL-PAUSED)
    (asserts! (> liquidity-amount u0) ERR-INVALID-AMOUNT)
    
    (let (
      (pool-data (unwrap! (map-get? pools { token-a: token-a, token-b: token-b }) ERR-POOL-NOT-FOUND))
      (user-liquidity-data (unwrap! (map-get? user-liquidity { user: tx-sender, token-a: token-a, token-b: token-b }) ERR-INSUFFICIENT-BALANCE))
      
      (reserve-a (get reserve-a pool-data))
      (reserve-b (get reserve-b pool-data))
      (total-liquidity (get total-liquidity pool-data))
      (user-amount (get amount user-liquidity-data))
      
      ;; Calculate withdrawal amounts
      (amount-a-out (/ (* liquidity-amount reserve-a) total-liquidity))
      (amount-b-out (/ (* liquidity-amount reserve-b) total-liquidity))
    )
      (asserts! (>= user-amount liquidity-amount) ERR-INSUFFICIENT-BALANCE)
      (asserts! (>= amount-a-out min-amount-a) ERR-SLIPPAGE-TOO-HIGH)
      (asserts! (>= amount-b-out min-amount-b) ERR-SLIPPAGE-TOO-HIGH)
      
      ;; Update pool reserves
      (map-set pools
        { token-a: token-a, token-b: token-b }
        (merge pool-data {
          reserve-a: (- reserve-a amount-a-out),
          reserve-b: (- reserve-b amount-b-out),
          total-liquidity: (- total-liquidity liquidity-amount)
        })
      )
      
      ;; Update user liquidity
      (map-set user-liquidity
        { user: tx-sender, token-a: token-a, token-b: token-b }
        (merge user-liquidity-data {
          amount: (- user-amount liquidity-amount)
        })
      )
      
      (ok { amount-a-out: amount-a-out, amount-b-out: amount-b-out })
    )
  )
)

;; Swap tokens with automatic price calculation
(define-public (swap-tokens (token-in principal) (token-out principal) (amount-in uint) (min-amount-out uint))
  (begin
    (asserts! (var-get pool-initialized) ERR-NOT-INITIALIZED)
    (asserts! (not (var-get pool-paused)) ERR-POOL-PAUSED)
    (asserts! (> amount-in u0) ERR-INVALID-AMOUNT)
    
    (let (
      ;; Try both pool configurations
      (pool-data-option-1 (map-get? pools { token-a: token-in, token-b: token-out }))
      (pool-data-option-2 (map-get? pools { token-a: token-out, token-b: token-in }))
      
      (pool-data (if (is-some pool-data-option-1)
        (unwrap! pool-data-option-1 ERR-POOL-NOT-FOUND)
        (unwrap! pool-data-option-2 ERR-POOL-NOT-FOUND)))
      
      (is-option-1 (is-some pool-data-option-1))
      
      ;; Get reserves based on token order
      (reserve-in (if is-option-1 (get reserve-a pool-data) (get reserve-b pool-data)))
      (reserve-out (if is-option-1 (get reserve-b pool-data) (get reserve-a pool-data)))
      
      ;; Calculate fee
      (fee-amount (/ (* amount-in (var-get fee-rate)) FEE-DENOMINATOR))
      (amount-in-after-fee (- amount-in fee-amount))
      
      ;; Calculate output using constant product formula
      (amount-out (/ (* amount-in-after-fee reserve-out) (+ reserve-in amount-in-after-fee)))
    )
      (asserts! (> reserve-in u0) ERR-INSUFFICIENT-LIQUIDITY)
      (asserts! (> reserve-out u0) ERR-INSUFFICIENT-LIQUIDITY)
      (asserts! (>= amount-out min-amount-out) ERR-SLIPPAGE-TOO-HIGH)
      (asserts! (< amount-out reserve-out) ERR-INSUFFICIENT-LIQUIDITY)
      
      ;; Update pool reserves
      (if is-option-1
        (map-set pools
          { token-a: token-in, token-b: token-out }
          (merge pool-data {
            reserve-a: (+ reserve-in amount-in),
            reserve-b: (- reserve-out amount-out),
            last-price: (/ (* (- reserve-out amount-out) u1000000) (+ reserve-in amount-in))
          })
        )
        (map-set pools
          { token-a: token-out, token-b: token-in }
          (merge pool-data {
            reserve-a: (- reserve-out amount-out),
            reserve-b: (+ reserve-in amount-in),
            last-price: (/ (* (+ reserve-in amount-in) u1000000) (- reserve-out amount-out))
          })
        )
      )
      
      ;; Update fee collection
      (let (
        (current-fees (default-to { accumulated-fees: u0 } (map-get? fee-collection { token: token-in })))
      )
        (map-set fee-collection
          { token: token-in }
          { accumulated-fees: (+ (get accumulated-fees current-fees) fee-amount) }
        )
      )
      
      (var-set total-fees-collected (+ (var-get total-fees-collected) fee-amount))
      
      (ok { amount-out: amount-out, fee-paid: fee-amount })
    )
  )
)

;; Admin function to set fee rate
(define-public (set-fee-rate (new-fee-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee-rate MAX-FEE-RATE) ERR-INVALID-FEE-RATE)
    (var-set fee-rate new-fee-rate)
    (ok true)
  )
)

;; Admin function to pause pool
(define-public (pause-pool)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set pool-paused true)
    (ok true)
  )
)

;; Admin function to unpause pool
(define-public (unpause-pool)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set pool-paused false)
    (ok true)
  )
)

;; Admin function to withdraw collected fees
(define-public (withdraw-fees (token principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (let (
      (fee-data (unwrap! (map-get? fee-collection { token: token }) ERR-INSUFFICIENT-BALANCE))
      (fees-to-withdraw (get accumulated-fees fee-data))
    )
      (asserts! (> fees-to-withdraw u0) ERR-INSUFFICIENT-BALANCE)
      
      (map-set fee-collection
        { token: token }
        { accumulated-fees: u0 }
      )
      
      (ok fees-to-withdraw)
    )
  )
)

;; Read-only functions

;; Get pool information
(define-read-only (get-pool-info (token-a principal) (token-b principal))
  (map-get? pools { token-a: token-a, token-b: token-b })
)

;; Get user liquidity balance
(define-read-only (get-user-balance (user principal) (token-a principal) (token-b principal))
  (map-get? user-liquidity { user: user, token-a: token-a, token-b: token-b })
)

;; Get current fee rate
(define-read-only (get-fee-rate)
  (var-get fee-rate)
)

;; Check if pool is paused
(define-read-only (is-pool-paused)
  (var-get pool-paused)
)

;; Get total fees collected
(define-read-only (get-total-fees-collected)
  (var-get total-fees-collected)
)

;; Get accumulated fees for specific token
(define-read-only (get-token-fees (token principal))
  (map-get? fee-collection { token: token })
)

;; Calculate swap output amount (for UI purposes)
(define-read-only (calculate-swap-output (token-in principal) (token-out principal) (amount-in uint))
  (let (
    (pool-data-option-1 (map-get? pools { token-a: token-in, token-b: token-out }))
    (pool-data-option-2 (map-get? pools { token-a: token-out, token-b: token-in }))
  )
    (if (is-some pool-data-option-1)
      (let (
        (pool-data (unwrap-panic pool-data-option-1))
        (reserve-in (get reserve-a pool-data))
        (reserve-out (get reserve-b pool-data))
        (fee-amount (/ (* amount-in (var-get fee-rate)) FEE-DENOMINATOR))
        (amount-in-after-fee (- amount-in fee-amount))
        (amount-out (/ (* amount-in-after-fee reserve-out) (+ reserve-in amount-in-after-fee)))
      )
        (ok { amount-out: amount-out, fee: fee-amount })
      )
      (if (is-some pool-data-option-2)
        (let (
          (pool-data (unwrap-panic pool-data-option-2))
          (reserve-in (get reserve-b pool-data))
          (reserve-out (get reserve-a pool-data))
          (fee-amount (/ (* amount-in (var-get fee-rate)) FEE-DENOMINATOR))
          (amount-in-after-fee (- amount-in fee-amount))
          (amount-out (/ (* amount-in-after-fee reserve-out) (+ reserve-in amount-in-after-fee)))
        )
          (ok { amount-out: amount-out, fee: fee-amount })
        )
        ERR-POOL-NOT-FOUND
      )
    )
  )
)

;; Check if pool is initialized
(define-read-only (is-pool-initialized)
  (var-get pool-initialized)
)

