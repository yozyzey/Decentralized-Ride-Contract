(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-state (err u105))
(define-constant err-expired (err u106))
(define-constant err-zone-not-found (err u107))
(define-constant err-invalid-zone-bounds (err u108))
(define-constant err-surge-calculation-error (err u109))
(define-constant err-driver-not-registered (err u110))
(define-constant err-insufficient-performance (err u111))
(define-constant err-bonus-already-claimed (err u112))
(define-constant err-bonus-pool-empty (err u113))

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

(define-map surge-zones
  { zone-id: uint }
  {
    name: (string-ascii 50),
    min-lat: int,
    max-lat: int,
    min-lon: int,
    max-lon: int,
    base-multiplier: uint,
    is-active: bool
  }
)

(define-map zone-demand
  { zone-id: uint }
  {
    active-requests: uint,
    available-drivers: uint,
    recent-completions: uint,
    last-updated: uint,
    current-multiplier: uint
  }
)

(define-map ride-zone-mapping
  { ride-id: uint }
  { zone-id: uint }
)

(define-map driver-stats
  { driver: principal }
  {
    total-rides: uint,
    completed-rides: uint,
    cancelled-rides: uint,
    total-earnings: uint,
    average-rating: uint,
    rating-count: uint,
    consecutive-completions: uint,
    last-bonus-claim: uint,
    total-bonuses-earned: uint,
    registration-block: uint
  }
)

(define-map ride-performance
  { ride-id: uint }
  {
    on-time-pickup: bool,
    route-efficiency: uint,
    customer-satisfaction: uint,
    bonus-eligible: bool
  }
)

(define-data-var platform-fee-rate uint u250)
(define-data-var next-zone-id uint u1)
(define-data-var surge-update-interval uint u10)
(define-data-var driver-bonus-pool uint u0)
(define-data-var bonus-claim-interval uint u1008)

(define-public (request-ride (pickup-lat int) (pickup-lon int) (dropoff-lat int) (dropoff-lon int) (base-fare uint))
  (let 
    (
      (ride-id (var-get next-ride-id))
      (expires-at (+ stacks-block-height u144))
      (zone-id-opt (find-zone-for-location pickup-lat pickup-lon))
      (surge-multiplier (get-current-surge-multiplier zone-id-opt))
      (final-fare (* base-fare surge-multiplier (/ u10000)))
    )
    (asserts! (> base-fare u0) err-insufficient-funds)
    (try! (stx-transfer? final-fare tx-sender (as-contract tx-sender)))
    
    (map-set rides
      { ride-id: ride-id }
      {
        passenger: tx-sender,
        driver: none,
        pickup-lat: pickup-lat,
        pickup-lon: pickup-lon,
        dropoff-lat: dropoff-lat,
        dropoff-lon: dropoff-lon,
        fare: final-fare,
        status: "requested",
        created-at: stacks-block-height,
        accepted-at: none,
        completed-at: none,
        expires-at: expires-at
      }
    )
    
    (map-set escrow-balances { ride-id: ride-id } { amount: final-fare })
    (match zone-id-opt
      zone-id (begin
        (map-set ride-zone-mapping { ride-id: ride-id } { zone-id: zone-id })
        (increment-zone-requests zone-id)
      )
      true
    )
    
    (var-set next-ride-id (+ ride-id u1))
    (ok ride-id)
  )
)

(define-private (get-current-surge-multiplier (zone-id-opt (optional uint)))
  (match zone-id-opt
    zone-id
    (match (map-get? zone-demand { zone-id: zone-id })
      demand (get current-multiplier demand)
      u10000
    )
    u10000
  )
)

(define-private (increment-zone-requests (zone-id uint))
  (match (map-get? zone-demand { zone-id: zone-id })
    demand
    (map-set zone-demand
      { zone-id: zone-id }
      (merge demand { 
        active-requests: (+ (get active-requests demand) u1),
        last-updated: stacks-block-height
      })
    )
    false
  )
)

(define-public (register-driver)
  (let ((driver tx-sender))
    (asserts! (is-none (map-get? driver-stats { driver: driver })) err-already-exists)
    (map-set driver-stats
      { driver: driver }
      {
        total-rides: u0,
        completed-rides: u0,
        cancelled-rides: u0,
        total-earnings: u0,
        average-rating: u0,
        rating-count: u0,
        consecutive-completions: u0,
        last-bonus-claim: u0,
        total-bonuses-earned: u0,
        registration-block: stacks-block-height
      })
    (ok true)
  )
)

(define-public (accept-ride (ride-id uint))
  (let 
    (
      (ride (unwrap! (map-get? rides { ride-id: ride-id }) err-not-found))
      (driver-data (unwrap! (map-get? driver-stats { driver: tx-sender }) err-driver-not-registered))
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
    
    (map-set driver-stats
      { driver: tx-sender }
      (merge driver-data {
        total-rides: (+ (get total-rides driver-data) u1)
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
      (driver-data (unwrap! (map-get? driver-stats { driver: driver }) err-driver-not-registered))
      (bonus-contribution (/ platform-fee u10))
    )
    (asserts! (is-eq tx-sender driver) err-unauthorized)
    (asserts! (is-eq (get status ride) "in-progress") err-invalid-state)
    (asserts! (is-near-location (get dropoff-lat ride) (get dropoff-lon ride) actual-dropoff-lat actual-dropoff-lon) err-invalid-state)
    
    (try! (as-contract (stx-transfer? driver-payment tx-sender driver)))
    (try! (as-contract (stx-transfer? (- platform-fee bonus-contribution) tx-sender contract-owner)))
    (var-set driver-bonus-pool (+ (var-get driver-bonus-pool) bonus-contribution))
    
    (map-set rides
      { ride-id: ride-id }
      (merge ride { 
        status: "completed",
        completed-at: (some stacks-block-height)
      })
    )
    
    (map-set driver-stats
      { driver: driver }
      (merge driver-data {
        completed-rides: (+ (get completed-rides driver-data) u1),
        total-earnings: (+ (get total-earnings driver-data) driver-payment),
        consecutive-completions: (+ (get consecutive-completions driver-data) u1)
      })
    )
    
    (map-set ride-performance
      { ride-id: ride-id }
      {
        on-time-pickup: true,
        route-efficiency: u100,
        customer-satisfaction: u5,
        bonus-eligible: true
      }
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
    
    (match (map-get? driver-stats { driver: user })
      driver-data
      (let ((new-avg-rating (/ (+ (* (get average-rating driver-data) (get rating-count driver-data)) rating)
                               (+ (get rating-count driver-data) u1))))
        (map-set driver-stats
          { driver: user }
          (merge driver-data {
            average-rating: new-avg-rating,
            rating-count: (+ (get rating-count driver-data) u1)
          })
        )
      )
      true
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

(define-public (create-surge-zone 
  (name (string-ascii 50)) 
  (min-lat int) (max-lat int) 
  (min-lon int) (max-lon int) 
  (base-multiplier uint))
  (let ((zone-id (var-get next-zone-id)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (< min-lat max-lat) (< min-lon max-lon)) err-invalid-zone-bounds)
    (asserts! (>= base-multiplier u10000) err-invalid-state)
    
    (map-set surge-zones 
      { zone-id: zone-id }
      {
        name: name,
        min-lat: min-lat,
        max-lat: max-lat,
        min-lon: min-lon,
        max-lon: max-lon,
        base-multiplier: base-multiplier,
        is-active: true
      })
    
    (map-set zone-demand
      { zone-id: zone-id }
      {
        active-requests: u0,
        available-drivers: u0,
        recent-completions: u0,
        last-updated: stacks-block-height,
        current-multiplier: base-multiplier
      })
    
    (var-set next-zone-id (+ zone-id u1))
    (ok zone-id)
  )
)

(define-public (update-zone-demand (zone-id uint) (driver-count-change int))
  (let ((demand (unwrap! (map-get? zone-demand { zone-id: zone-id }) err-zone-not-found))
        (zone (unwrap! (map-get? surge-zones { zone-id: zone-id }) err-zone-not-found)))
    (asserts! (get is-active zone) err-invalid-state)
    
    (let ((new-driver-count (if (>= driver-count-change 0) 
                              (+ (get available-drivers demand) (to-uint driver-count-change))
                              (if (> (get available-drivers demand) (to-uint (abs driver-count-change)))
                                (- (get available-drivers demand) (to-uint (abs driver-count-change)))
                                u0)))
          (new-multiplier (calculate-surge-multiplier zone-id)))
      
      (map-set zone-demand
        { zone-id: zone-id }
        (merge demand {
          available-drivers: new-driver-count,
          last-updated: stacks-block-height,
          current-multiplier: new-multiplier
        }))
      
      (ok new-multiplier)
    )
  )
)

(define-private (calculate-surge-multiplier (zone-id uint))
  (let ((demand (unwrap! (map-get? zone-demand { zone-id: zone-id }) u10000))
        (zone (unwrap! (map-get? surge-zones { zone-id: zone-id }) u10000))
        (base-multiplier (get base-multiplier zone))
        (requests (get active-requests demand))
        (drivers (get available-drivers demand)))
    
    (if (or (is-eq drivers u0) (is-eq requests u0))
      base-multiplier
      (let ((demand-ratio (/ (* requests u100) drivers)))
        (if (> demand-ratio u150)
          (* base-multiplier u20000 (/ u10000))
          (if (> demand-ratio u120)
            (* base-multiplier u15000 (/ u10000))
            (if (> demand-ratio u80)
              base-multiplier
              (* base-multiplier u8000 (/ u10000)))))
      )
    )
  )
)

(define-private (find-zone-for-location (lat int) (lon int))
  (let ((zone-id u1))
    (if (is-location-in-zone lat lon zone-id)
      (some zone-id)
      none
    )
  )
)

(define-private (is-location-in-zone (lat int) (lon int) (zone-id uint))
  (match (map-get? surge-zones { zone-id: zone-id })
    zone
    (and 
      (and (>= lat (get min-lat zone)) (<= lat (get max-lat zone)))
      (and (>= lon (get min-lon zone)) (<= lon (get max-lon zone)))
      (get is-active zone)
    )
    false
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

(define-read-only (get-surge-zone (zone-id uint))
  (map-get? surge-zones { zone-id: zone-id })
)

(define-read-only (get-zone-demand-info (zone-id uint))
  (map-get? zone-demand { zone-id: zone-id })
)

(define-read-only (get-current-surge-rate (pickup-lat int) (pickup-lon int))
  (let ((zone-id-opt (find-zone-for-location pickup-lat pickup-lon)))
    (match zone-id-opt
      zone-id
      (match (map-get? zone-demand { zone-id: zone-id })
        demand (some (get current-multiplier demand))
        (some u10000)
      )
      (some u10000)
    )
  )
)

(define-read-only (calculate-ride-fare (pickup-lat int) (pickup-lon int) (base-fare uint))
  (let ((zone-id-opt (find-zone-for-location pickup-lat pickup-lon))
        (surge-multiplier (get-current-surge-multiplier zone-id-opt)))
    (some (* base-fare surge-multiplier (/ u10000)))
  )
)

(define-read-only (get-ride-zone (ride-id uint))
  (map-get? ride-zone-mapping { ride-id: ride-id })
)

(define-read-only (get-zone-count)
  (- (var-get next-zone-id) u1)
)

(define-read-only (is-surge-active (zone-id uint))
  (match (map-get? zone-demand { zone-id: zone-id })
    demand (some (> (get current-multiplier demand) u10000))
    none
  )
)

(define-public (claim-performance-bonus)
  (let ((driver tx-sender)
        (driver-data (unwrap! (map-get? driver-stats { driver: driver }) err-driver-not-registered))
        (blocks-since-last-claim (- stacks-block-height (get last-bonus-claim driver-data)))
        (bonus-pool (var-get driver-bonus-pool)))
    
    (asserts! (>= blocks-since-last-claim (var-get bonus-claim-interval)) err-bonus-already-claimed)
    (asserts! (> bonus-pool u0) err-bonus-pool-empty)
    
    (let ((performance-score (calculate-driver-performance-score driver))
          (bonus-amount (calculate-bonus-amount driver performance-score bonus-pool)))
      
      (asserts! (>= performance-score u70) err-insufficient-performance)
      (asserts! (>= bonus-pool bonus-amount) err-bonus-pool-empty)
      
      (try! (as-contract (stx-transfer? bonus-amount tx-sender driver)))
      (var-set driver-bonus-pool (- bonus-pool bonus-amount))
      
      (map-set driver-stats
        { driver: driver }
        (merge driver-data {
          last-bonus-claim: stacks-block-height,
          total-bonuses-earned: (+ (get total-bonuses-earned driver-data) bonus-amount),
          consecutive-completions: u0
        })
      )
      
      (ok bonus-amount)
    )
  )
)

(define-private (calculate-driver-performance-score (driver principal))
  (let ((driver-data (unwrap! (map-get? driver-stats { driver: driver }) u0)))
    (let ((completion-rate (if (> (get total-rides driver-data) u0)
                             (/ (* (get completed-rides driver-data) u100) (get total-rides driver-data))
                             u0))
          (avg-rating (get average-rating driver-data))
          (consecutive-bonus (min (get consecutive-completions driver-data) u10)))
      (+ (/ (* completion-rate u40) u100)
         (/ (* avg-rating u40) u5)
         (/ (* consecutive-bonus u20) u10))
    )
  )
)

(define-private (calculate-bonus-amount (driver principal) (performance-score uint) (pool uint))
  (let ((driver-data (unwrap! (map-get? driver-stats { driver: driver }) u0))
        (base-share (/ pool u100)))
    (if (>= performance-score u90)
      (* base-share u5)
      (if (>= performance-score u80)
        (* base-share u3)
        (* base-share u2))
    )
  )
)

(define-private (min (a uint) (b uint))
  (if (<= a b) a b)
)

(define-read-only (get-driver-stats (driver principal))
  (map-get? driver-stats { driver: driver })
)

(define-read-only (get-driver-performance-score (driver principal))
  (ok (calculate-driver-performance-score driver))
)

(define-read-only (get-bonus-pool-balance)
  (var-get driver-bonus-pool)
)

(define-read-only (can-claim-bonus (driver principal))
  (match (map-get? driver-stats { driver: driver })
    driver-data
    (let ((blocks-since-last (- stacks-block-height (get last-bonus-claim driver-data)))
          (performance-score (calculate-driver-performance-score driver)))
      (ok {
        eligible: (and (>= blocks-since-last (var-get bonus-claim-interval))
                      (>= performance-score u70)
                      (> (var-get driver-bonus-pool) u0)),
        performance-score: performance-score,
        blocks-until-eligible: (if (>= blocks-since-last (var-get bonus-claim-interval))
                                u0
                                (- (var-get bonus-claim-interval) blocks-since-last)),
        estimated-bonus: (calculate-bonus-amount driver performance-score (var-get driver-bonus-pool))
      })
    )
    err-driver-not-registered
  )
)

(define-read-only (get-driver-completion-rate (driver principal))
  (match (map-get? driver-stats { driver: driver })
    driver-data
    (if (> (get total-rides driver-data) u0)
      (some (/ (* (get completed-rides driver-data) u100) (get total-rides driver-data)))
      (some u0)
    )
    none
  )
)

(define-read-only (get-ride-performance (ride-id uint))
  (map-get? ride-performance { ride-id: ride-id })
)

(define-read-only (get-top-driver-stats (driver principal))
  (match (map-get? driver-stats { driver: driver })
    driver-data
    (ok {
      completion-rate: (if (> (get total-rides driver-data) u0)
                         (/ (* (get completed-rides driver-data) u100) (get total-rides driver-data))
                         u0),
      average-rating: (get average-rating driver-data),
      total-earnings: (get total-earnings driver-data),
      total-bonuses: (get total-bonuses-earned driver-data),
      consecutive-streak: (get consecutive-completions driver-data),
      performance-score: (calculate-driver-performance-score driver)
    })
    err-driver-not-registered
  )
)
