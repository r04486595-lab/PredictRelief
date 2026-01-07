;; PredictRelief - Decentralized Crisis Prediction Network
;; A blockchain-based system for submitting, validating, and resolving crisis predictions
;; with staking, reputation tracking, and community voting

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-invalid-prediction (err u101))
(define-constant err-prediction-not-found (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-insufficient-stake (err u104))
(define-constant err-prediction-expired (err u105))
(define-constant err-prediction-already-resolved (err u106))
(define-constant err-invalid-parameters (err u107))
(define-constant err-validator-not-found (err u108))
(define-constant err-voting-closed (err u109))
(define-constant err-insufficient-reputation (err u110))
(define-constant err-stake-transfer-failed (err u111))

;; Minimum stake requirement (1 STX = 1000000 microSTX)
(define-constant min-stake-amount u1000000)

;; Voting thresholds
(define-constant alert-vote-threshold u700) ;; 70% approval triggers alert
(define-constant min-votes-for-alert u10)

;; Crisis type constants
(define-constant crisis-type-natural-disaster u1)
(define-constant crisis-type-economic u2)
(define-constant crisis-type-health u3)
(define-constant crisis-type-security u4)
(define-constant crisis-type-climate u5)

;; Data Variables
(define-data-var next-prediction-id uint u1)
(define-data-var next-validator-id uint u1)
(define-data-var total-predictions uint u0)
(define-data-var total-resolved uint u0)
(define-data-var contract-pool uint u0)

;; Data Maps

;; Predictions storage
(define-map predictions
  { prediction-id: uint }
  {
    validator: principal,
    crisis-type: uint,
    location: (string-ascii 100),
    severity: uint,
    probability: uint,
    timeframe: uint,
    evidence-hash: (buff 32),
    stake-amount: uint,
    submitted-at: uint,
    expires-at: uint,
    total-votes: uint,
    positive-votes: uint,
    negative-votes: uint,
    is-resolved: bool,
    outcome: bool,
    is-alert: bool
  }
)

;; Validator information and reputation
(define-map validators
  { validator: principal }
  {
    validator-id: uint,
    total-predictions: uint,
    correct-predictions: uint,
    incorrect-predictions: uint,
    reputation-score: uint,
    total-staked: uint,
    total-earned: uint,
    registered-at: uint,
    last-active: uint
  }
)

;; Voting records
(define-map votes
  { prediction-id: uint, voter: principal }
  {
    vote: bool,
    voted-at: uint,
    vote-weight: uint
  }
)

;; Stakes locked per prediction
(define-map prediction-stakes
  { prediction-id: uint }
  { locked-amount: uint }
)

;; Alert generation tracking
(define-map alerts
  { prediction-id: uint }
  {
    triggered-at: uint,
    vote-percentage: uint,
    total-validators: uint
  }
)

;; Read-only functions

;; Get prediction details
(define-read-only (get-prediction (prediction-id uint))
  (map-get? predictions { prediction-id: prediction-id })
)

;; Get validator information
(define-read-only (get-validator (validator principal))
  (map-get? validators { validator: validator })
)

;; Get vote information
(define-read-only (get-vote (prediction-id uint) (voter principal))
  (map-get? votes { prediction-id: prediction-id, voter: voter })
)

;; Get alert status
(define-read-only (get-alert (prediction-id uint))
  (map-get? alerts { prediction-id: prediction-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-predictions: (var-get total-predictions),
    total-resolved: (var-get total-resolved),
    contract-pool: (var-get contract-pool),
    next-prediction-id: (var-get next-prediction-id)
  }
)

;; Calculate validator accuracy percentage
(define-read-only (get-validator-accuracy (validator principal))
  (match (map-get? validators { validator: validator })
    validator-data
    (let
      (
        (total (get total-predictions validator-data))
        (correct (get correct-predictions validator-data))
      )
      (if (> total u0)
        (ok (/ (* correct u1000) total))
        (ok u0)
      )
    )
    (err err-validator-not-found)
  )
)

;; Calculate vote percentage for a prediction
(define-read-only (get-vote-percentage (prediction-id uint))
  (match (map-get? predictions { prediction-id: prediction-id })
    prediction
    (let
      (
        (total (get total-votes prediction))
        (positive (get positive-votes prediction))
      )
      (if (> total u0)
        (ok (/ (* positive u1000) total))
        (ok u0)
      )
    )
    (err err-prediction-not-found)
  )
)

;; Public functions

;; Register as a validator
(define-public (register-validator)
  (let
    (
      (validator tx-sender)
      (validator-id (var-get next-validator-id))
      (existing (map-get? validators { validator: validator }))
    )
    (if (is-some existing)
      (ok false) ;; Already registered
      (begin
        (map-set validators
          { validator: validator }
          {
            validator-id: validator-id,
            total-predictions: u0,
            correct-predictions: u0,
            incorrect-predictions: u0,
            reputation-score: u1000,
            total-staked: u0,
            total-earned: u0,
            registered-at: stacks-block-height,
            last-active: stacks-block-height
          }
        )
        (var-set next-validator-id (+ validator-id u1))
        (ok true)
      )
    )
  )
)

;; Submit a crisis prediction
(define-public (submit-prediction
  (crisis-type uint)
  (location (string-ascii 100))
  (severity uint)
  (probability uint)
  (timeframe uint)
  (evidence-hash (buff 32))
  (stake-amount uint)
  )
  (let
    (
      (prediction-id (var-get next-prediction-id))
      (validator tx-sender)
      (expires-at (+ stacks-block-height timeframe))
    )
    ;; Validate inputs
    (asserts! (and (>= crisis-type u1) (<= crisis-type u5)) err-invalid-parameters)
    (asserts! (and (>= severity u1) (<= severity u10)) err-invalid-parameters)
    (asserts! (and (>= probability u0) (<= probability u1000)) err-invalid-parameters)
    (asserts! (> timeframe u0) err-invalid-parameters)
    (asserts! (>= stake-amount min-stake-amount) err-insufficient-stake)

    ;; Ensure validator is registered
    (if (is-none (map-get? validators { validator: validator }))
      (unwrap! (register-validator) err-invalid-parameters)
      true
    )

    ;; Transfer stake to contract
    (unwrap! (stx-transfer? stake-amount validator (as-contract tx-sender)) err-stake-transfer-failed)

    ;; Create prediction
    (map-set predictions
      { prediction-id: prediction-id }
      {
        validator: validator,
        crisis-type: crisis-type,
        location: location,
        severity: severity,
        probability: probability,
        timeframe: timeframe,
        evidence-hash: evidence-hash,
        stake-amount: stake-amount,
        submitted-at: stacks-block-height,
        expires-at: expires-at,
        total-votes: u0,
        positive-votes: u0,
        negative-votes: u0,
        is-resolved: false,
        outcome: false,
        is-alert: false
      }
    )

    ;; Track stake
    (map-set prediction-stakes
      { prediction-id: prediction-id }
      { locked-amount: stake-amount }
    )

    ;; Update validator stats
    (match (map-get? validators { validator: validator })
      validator-data
      (map-set validators
        { validator: validator }
        (merge validator-data
          {
            total-predictions: (+ (get total-predictions validator-data) u1),
            total-staked: (+ (get total-staked validator-data) stake-amount),
            last-active: stacks-block-height
          }
        )
      )
      false
    )

    ;; Update contract state
    (var-set next-prediction-id (+ prediction-id u1))
    (var-set total-predictions (+ (var-get total-predictions) u1))

    (ok prediction-id)
  )
)

;; Vote on a prediction
(define-public (vote-on-prediction (prediction-id uint) (vote bool))
  (let
    (
      (voter tx-sender)
      (current-block stacks-block-height)
      (prediction (unwrap! (map-get? predictions { prediction-id: prediction-id }) err-prediction-not-found))
      (expires-at (get expires-at prediction))
    )
    ;; Validate voting conditions
    (asserts! (< current-block expires-at) err-voting-closed)
    (asserts! (is-eq (get is-resolved prediction) false) err-prediction-already-resolved)
    (asserts! (is-none (map-get? votes { prediction-id: prediction-id, voter: voter })) err-already-voted)

    ;; Get voter reputation
    (let
      (
        (vote-weight
          (default-to u1000
            (get reputation-score (map-get? validators { validator: voter }))
          )
        )
      )
      ;; Record vote
      (map-set votes
        { prediction-id: prediction-id, voter: voter }
        {
          vote: vote,
          voted-at: current-block,
          vote-weight: vote-weight
        }
      )

      ;; Update prediction vote counts
      (map-set predictions
        { prediction-id: prediction-id }
        (merge prediction
          {
            total-votes: (+ (get total-votes prediction) u1),
            positive-votes: (if vote (+ (get positive-votes prediction) u1) (get positive-votes prediction)),
            negative-votes: (if vote (get negative-votes prediction) (+ (get negative-votes prediction) u1))
          }
        )
      )

      ;; Check if alert threshold is met
      (let
        (
          (updated-prediction (unwrap-panic (map-get? predictions { prediction-id: prediction-id })))
          (total-votes (get total-votes updated-prediction))
          (positive-votes (get positive-votes updated-prediction))
        )
        (if (and (>= total-votes min-votes-for-alert)
                 (>= (/ (* positive-votes u1000) total-votes) alert-vote-threshold))
          (begin
            (map-set predictions
              { prediction-id: prediction-id }
              (merge updated-prediction { is-alert: true })
            )
            (map-set alerts
              { prediction-id: prediction-id }
              {
                triggered-at: current-block,
                vote-percentage: (/ (* positive-votes u1000) total-votes),
                total-validators: total-votes
              }
            )
          )
          false
        )
      )

      (ok true)
    )
  )
)

;; Resolve a prediction
(define-public (resolve-prediction (prediction-id uint) (outcome bool))
  (let
    (
      (resolver tx-sender)
      (prediction (unwrap! (map-get? predictions { prediction-id: prediction-id }) err-prediction-not-found))
      (validator (get validator prediction))
      (stake-amount (get stake-amount prediction))
      (is-correct outcome)
    )
    ;; Only contract owner can resolve for now
    (asserts! (is-eq resolver contract-owner) err-not-authorized)
    ;; Validate resolution conditions
    (asserts! (is-eq (get is-resolved prediction) false) err-prediction-already-resolved)

    ;; Update prediction status
    (map-set predictions
      { prediction-id: prediction-id }
      (merge prediction
        {
          is-resolved: true,
          outcome: outcome
        }
      )
    )

    ;; Handle stake and rewards
    (if is-correct
      ;; Correct prediction: return stake + reward
      (let
        (
          (reward (/ stake-amount u2))
          (total-payout (+ stake-amount reward))
          (validator-data (unwrap! (map-get? validators { validator: validator }) err-validator-not-found))
        )
        (unwrap-panic (as-contract (stx-transfer? total-payout tx-sender validator)))
        ;; Update validator - correct prediction
        (map-set validators
          { validator: validator }
          (merge validator-data
            {
              correct-predictions: (+ (get correct-predictions validator-data) u1),
              reputation-score: (+ (get reputation-score validator-data) u100),
              total-earned: (+ (get total-earned validator-data) reward)
            }
          )
        )
      )
      ;; Incorrect prediction: stake goes to pool
      (let
        (
          (validator-data (unwrap! (map-get? validators { validator: validator }) err-validator-not-found))
          (current-reputation (get reputation-score validator-data))
          (penalty u50)
          (new-reputation (if (> current-reputation penalty) (- current-reputation penalty) u0))
        )
        (var-set contract-pool (+ (var-get contract-pool) stake-amount))
        ;; Update validator - incorrect prediction
        (map-set validators
          { validator: validator }
          (merge validator-data
            {
              incorrect-predictions: (+ (get incorrect-predictions validator-data) u1),
              reputation-score: new-reputation
            }
          )
        )
      )
    )

    ;; Update global stats
    (var-set total-resolved (+ (var-get total-resolved) u1))

    (ok true)
  )
)

;; Administrative function to add funds to reward pool
(define-public (fund-contract (amount uint))
  (let
    (
      (sender tx-sender)
    )
    (unwrap! (stx-transfer? amount sender (as-contract tx-sender)) err-stake-transfer-failed)
    (var-set contract-pool (+ (var-get contract-pool) amount))
    (ok true)
  )
)

;; title: predict-relief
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

