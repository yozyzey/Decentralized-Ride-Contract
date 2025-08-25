(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-state (err u105))
(define-constant err-expired (err u106))

(define-data-var next-ride-id uint u1)

(define-map rides
  { ride-id: uint }
  {
    passenger: principal,
    driver: (optional principal),
    pickup-lat: int,
    pickup-lon: int,
    dropoff-lat: int,
    dropoff-lon: int,
    fare: uint,
    status: (string-ascii 20),
    created-at: uint,
    accepted-at: (optional uint),
    completed-at: (optional uint),
    expires-at: uint
  }
)

(define-map user-ratings
  { user: principal }
  { total-rating: uint, rating-count: uint }
)

(define-map escrow-balances
  { ride-id: uint }
  { amount: uint }
)

(define-data-var platform-fee-rate uint u250)

(define-public (request-ride (pickup-lat int) (pickup-lon int) (dropoff-lat int) (dropoff-lon int) (fare uint))
  (let 
    (
      (ride-id (var-get next-ride-id))
      (expires-at (+ stacks-block-height u144))
    )
    (asserts! (> fare u0) err-insufficient-funds)
    (try! (stx-transfer? fare tx-sender (as-contract tx-sender)))
    
    (map-set rides
      { ride-id: ride-id }
      {
        passenger: tx-sender,
        driver: none,
        pickup-lat: pickup-lat,
        pickup-lon: pickup-lon,
        dropoff-lat: dropoff-lat,
        dropoff-lon: dropoff-lon,
        fare: fare,
        status: "requested",
        created-at: stacks-block-height,
        accepted-at: none,
        completed-at: none,
        expires-at: expires-at
      }
    )
    
    (map-set escrow-balances { ride-id: ride-id } { amount: fare })
    (var-set next-ride-id (+ ride-id u1))
    (ok ride-id)
  )
)

(define-public (accept-ride (ride-id uint))
  (let 
    (
      (ride (unwrap! (map-get? rides { ride-id: ride-id }) err-not-found))
    )
    (asserts! (is-eq (get status ride) "requested") err-invalid-state)
    (asserts! (< stacks-block-height (get expires-at ride)) err-expired)
    
    (map-set rides
      { ride-id: ride-id }
      (merge ride {
        driver: (some tx-sender),
        status: "accepted",
        accepted-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

(define-public (start-ride (ride-id uint))
  (let 
    (
      (ride (unwrap! (map-get? rides { ride-id: ride-id }) err-not-found))
      (driver (unwrap! (get driver ride) err-unauthorized))
    )
    (asserts! (is-eq tx-sender driver) err-unauthorized)
    (asserts! (is-eq (get status ride) "accepted") err-invalid-state)
    
    (map-set rides
      { ride-id: ride-id }
      (merge ride { status: "in-progress" })
    )
    (ok true)
  )
)

(define-public (complete-ride (ride-id uint) (actual-dropoff-lat int) (actual-dropoff-lon int))
  (let 
    (
      (ride (unwrap! (map-get? rides { ride-id: ride-id }) err-not-found))
      (driver (unwrap! (get driver ride) err-unauthorized))
      (escrow (unwrap! (map-get? escrow-balances { ride-id: ride-id }) err-not-found))
      (fare (get amount escrow))
      (platform-fee (/ (* fare (var-get platform-fee-rate)) u10000))
      (driver-payment (- fare platform-fee))
    )
    (asserts! (is-eq tx-sender driver) err-unauthorized)
    (asserts! (is-eq (get status ride) "in-progress") err-invalid-state)
    (asserts! (is-near-location (get dropoff-lat ride) (get dropoff-lon ride) actual-dropoff-lat actual-dropoff-lon) err-invalid-state)
    
    (try! (as-contract (stx-transfer? driver-payment tx-sender driver)))
    (try! (as-contract (stx-transfer? platform-fee tx-sender contract-owner)))
    
    (map-set rides
      { ride-id: ride-id }
      (merge ride { 
        status: "completed",
        completed-at: (some stacks-block-height)
      })
    )
    
    (map-delete escrow-balances { ride-id: ride-id })
    (ok driver-payment)
  )
)

(define-public (cancel-ride (ride-id uint))
  (let 
    (
      (ride (unwrap! (map-get? rides { ride-id: ride-id }) err-not-found))
      (passenger (get passenger ride))
      (escrow (unwrap! (map-get? escrow-balances { ride-id: ride-id }) err-not-found))
      (refund-amount (get amount escrow))
    )
    (asserts! (or (is-eq tx-sender passenger) (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (or (is-eq (get status ride) "requested") (is-eq (get status ride) "accepted")) err-invalid-state)
    
    (try! (as-contract (stx-transfer? refund-amount tx-sender passenger)))
    
    (map-set rides
      { ride-id: ride-id }
      (merge ride { status: "cancelled" })
    )
    
    (map-delete escrow-balances { ride-id: ride-id })
    (ok refund-amount)
  )
)

(define-public (rate-user (user principal) (rating uint))
  (let 
    (
      (current-rating (default-to { total-rating: u0, rating-count: u0 } (map-get? user-ratings { user: user })))
      (new-total (+ (get total-rating current-rating) rating))
      (new-count (+ (get rating-count current-rating) u1))
    )
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-state)
    
    (map-set user-ratings
      { user: user }
      { total-rating: new-total, rating-count: new-count }
    )
    (ok true)
  )
)

(define-public (set-platform-fee (new-fee-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee-rate u1000) err-invalid-state)
    (var-set platform-fee-rate new-fee-rate)
    (ok true)
  )
)

(define-read-only (get-ride (ride-id uint))
  (map-get? rides { ride-id: ride-id })
)

(define-read-only (get-next-ride-id)
  (var-get next-ride-id)
)

(define-read-only (get-user-rating (user principal))
  (let 
    (
      (rating-data (default-to { total-rating: u0, rating-count: u0 } (map-get? user-ratings { user: user })))
    )
    (if (> (get rating-count rating-data) u0)
      (some (/ (get total-rating rating-data) (get rating-count rating-data)))
      none
    )
  )
)

(define-read-only (get-escrow-balance (ride-id uint))
  (map-get? escrow-balances { ride-id: ride-id })
)

(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-rate)
)

(define-read-only (is-ride-expired (ride-id uint))
  (match (map-get? rides { ride-id: ride-id })
    ride (>= stacks-block-height (get expires-at ride))
    false
  )
)

(define-private (is-near-location (expected-lat int) (expected-lon int) (actual-lat int) (actual-lon int))
  (let 
    (
      (lat-diff (if (>= actual-lat expected-lat) (- actual-lat expected-lat) (- expected-lat actual-lat)))
      (lon-diff (if (>= actual-lon expected-lon) (- actual-lon expected-lon) (- expected-lon actual-lon)))
      (tolerance 1000)
    )
    (and (<= lat-diff tolerance) (<= lon-diff tolerance))
  )
)

(define-private (abs (value int))
  (if (>= value 0) value (- value))
)

(define-read-only (get-ride-status (ride-id uint))
  (match (map-get? rides { ride-id: ride-id })
    ride (some (get status ride))
    none
  )
)

(define-read-only (get-ride-count)
  (- (var-get next-ride-id) u1)
)
