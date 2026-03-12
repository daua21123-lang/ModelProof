;; ModelProof - Blockchain Neural IP Rights Protection System
;; A comprehensive smart contract for protecting intellectual property rights of trained neural network models
;; Built on Stacks blockchain with Clarity smart contract language

;; Constants
(define-constant ERR_UNAUTHORIZED (err u1001))
(define-constant ERR_MODEL_NOT_FOUND (err u1002))
(define-constant ERR_MODEL_ALREADY_REGISTERED (err u1003))
(define-constant ERR_INVALID_LICENSE_TYPE (err u1004))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u1005))
(define-constant ERR_LICENSE_EXPIRED (err u1006))
(define-constant ERR_INVALID_PROOF (err u1007))
(define-constant ERR_CHALLENGE_PERIOD_ACTIVE (err u1008))
(define-constant ERR_TRANSFER_LOCKED (err u1009))
(define-constant ERR_INVALID_PARAMETERS (err u1010))

;; License types
(define-constant LICENSE_OPEN_SOURCE u0)
(define-constant LICENSE_RESEARCH u1)
(define-constant LICENSE_COMMERCIAL u2)
(define-constant LICENSE_CUSTOM u3)

;; Model status constants
(define-constant STATUS_ACTIVE u0)
(define-constant STATUS_CHALLENGED u1)
(define-constant STATUS_DISPUTED u2)
(define-constant STATUS_REVOKED u3)

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Data structures
(define-map models
    { model-id: (buff 32) }
    {
        owner: principal,
        name: (string-ascii 128),
        description: (string-utf8 512),
        model-hash: (buff 32),
        metadata-hash: (buff 32),
        registration-block: uint,
        last-updated: uint,
        status: uint,
        challenge-expiry: uint
    }
)

(define-map model-licenses
    { model-id: (buff 32) }
    {
        license-type: uint,
        usage-fee: uint,
        royalty-rate: uint,
        commercial-allowed: bool,
        redistribution-allowed: bool,
        modification-allowed: bool,
        license-duration: uint,
        license-expiry: uint
    }
)

(define-map usage-records
    { model-id: (buff 32), user: principal, usage-id: uint }
    {
        timestamp: uint,
        usage-type: uint,
        fee-paid: uint,
        license-verified: bool,
        inference-count: uint
    }
)

(define-map ownership-proofs
    { model-id: (buff 32) }
    {
        training-proof: (buff 64),
        parameter-proof: (buff 64),
        architecture-proof: (buff 32),
        dataset-proof: (buff 32),
        timestamp-proof: uint
    }
)

(define-map challenges
    { challenge-id: uint }
    {
        model-id: (buff 32),
        challenger: principal,
        challenge-type: uint,
        evidence-hash: (buff 32),
        stake-amount: uint,
        challenge-block: uint,
        resolution-block: uint,
        status: uint
    }
)

(define-map transfer-locks
    { model-id: (buff 32) }
    {
        locked-until: uint,
        lock-reason: uint,
        locked-by: principal
    }
)

;; Data variables
(define-data-var next-usage-id uint u0)
(define-data-var next-challenge-id uint u0)
(define-data-var total-models-registered uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5%
(define-data-var challenge-period uint u1008) ;; ~1 week in blocks
(define-data-var min-challenge-stake uint u1000000) ;; 1 STX

;; Private functions
(define-private (is-valid-model-id (model-id (buff 32)))
    (> (len model-id) u0)
)

(define-private (is-model-owner (model-id (buff 32)) (user principal))
    (match (map-get? models { model-id: model-id })
        model-info (is-eq (get owner model-info) user)
        false
    )
)

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount (var-get platform-fee-rate)) u10000)
)

(define-private (increment-usage-id)
    (let ((current-id (var-get next-usage-id)))
        (var-set next-usage-id (+ current-id u1))
        current-id
    )
)

(define-private (increment-challenge-id)
    (let ((current-id (var-get next-challenge-id)))
        (var-set next-challenge-id (+ current-id u1))
        current-id
    )
)

(define-private (is-license-valid (model-id (buff 32)))
    (match (map-get? model-licenses { model-id: model-id })
        license-info 
            (or 
                (is-eq (get license-expiry license-info) u0)
                (> (get license-expiry license-info) stacks-block-height)
            )
        false
    )
)

;; Public functions

;; Register a new neural network model
(define-public (register-model 
    (model-id (buff 32))
    (name (string-ascii 128))
    (description (string-utf8 512))
    (model-hash (buff 32))
    (metadata-hash (buff 32))
    (training-proof (buff 64))
    (parameter-proof (buff 64))
    (architecture-proof (buff 32))
    (dataset-proof (buff 32))
    )
    (let (
        (existing-model (map-get? models { model-id: model-id }))
    )
        (asserts! (is-none existing-model) ERR_MODEL_ALREADY_REGISTERED)
        (asserts! (is-valid-model-id model-id) ERR_INVALID_PARAMETERS)
        (asserts! (> (len name) u0) ERR_INVALID_PARAMETERS)
        
        ;; Store model information
        (map-set models
            { model-id: model-id }
            {
                owner: tx-sender,
                name: name,
                description: description,
                model-hash: model-hash,
                metadata-hash: metadata-hash,
                registration-block: stacks-block-height,
                last-updated: stacks-block-height,
                status: STATUS_ACTIVE,
                challenge-expiry: (+ stacks-block-height (var-get challenge-period))
            }
        )
        
        ;; Store ownership proofs
        (map-set ownership-proofs
            { model-id: model-id }
            {
                training-proof: training-proof,
                parameter-proof: parameter-proof,
                architecture-proof: architecture-proof,
                dataset-proof: dataset-proof,
                timestamp-proof: stacks-block-height
            }
        )
        
        ;; Set default license (open source)
        (map-set model-licenses
            { model-id: model-id }
            {
                license-type: LICENSE_OPEN_SOURCE,
                usage-fee: u0,
                royalty-rate: u0,
                commercial-allowed: true,
                redistribution-allowed: true,
                modification-allowed: true,
                license-duration: u0,
                license-expiry: u0
            }
        )
        
        ;; Update total models count
        (var-set total-models-registered (+ (var-get total-models-registered) u1))
        
        (ok model-id)
    )
)

;; Set licensing terms for a model
(define-public (set-license-terms
    (model-id (buff 32))
    (license-type uint)
    (usage-fee uint)
    (royalty-rate uint)
    (commercial-allowed bool)
    (redistribution-allowed bool)
    (modification-allowed bool)
    (license-duration uint)
    )
    (let (
        (model-info (unwrap! (map-get? models { model-id: model-id }) ERR_MODEL_NOT_FOUND))
    )
        (asserts! (is-eq (get owner model-info) tx-sender) ERR_UNAUTHORIZED)
        (asserts! (<= license-type LICENSE_CUSTOM) ERR_INVALID_LICENSE_TYPE)
        (asserts! (<= royalty-rate u10000) ERR_INVALID_PARAMETERS) ;; Max 100%
        
        (map-set model-licenses
            { model-id: model-id }
            {
                license-type: license-type,
                usage-fee: usage-fee,
                royalty-rate: royalty-rate,
                commercial-allowed: commercial-allowed,
                redistribution-allowed: redistribution-allowed,
                modification-allowed: modification-allowed,
                license-duration: license-duration,
                license-expiry: (if (> license-duration u0) 
                                   (+ stacks-block-height license-duration) 
                                   u0)
            }
        )
        
        ;; Update model last-updated timestamp
        (map-set models
            { model-id: model-id }
            (merge model-info { last-updated: stacks-block-height })
        )
        
        (ok true)
    )
)

;; Record model usage
(define-public (record-usage
    (model-id (buff 32))
    (usage-type uint)
    (inference-count uint)
    )
    (let (
        (model-info (unwrap! (map-get? models { model-id: model-id }) ERR_MODEL_NOT_FOUND))
        (license-info (unwrap! (map-get? model-licenses { model-id: model-id }) ERR_MODEL_NOT_FOUND))
        (usage-id (increment-usage-id))
        (required-fee (get usage-fee license-info))
    )
        (asserts! (is-eq (get status model-info) STATUS_ACTIVE) ERR_MODEL_NOT_FOUND)
        (asserts! (is-license-valid model-id) ERR_LICENSE_EXPIRED)
        
        ;; Handle payment if fee required
        (if (> required-fee u0)
            (begin
                (try! (stx-transfer? required-fee tx-sender (get owner model-info)))
                true
            )
            true
        )
        
        ;; Record usage
        (map-set usage-records
            { model-id: model-id, user: tx-sender, usage-id: usage-id }
            {
                timestamp: stacks-block-height,
                usage-type: usage-type,
                fee-paid: required-fee,
                license-verified: true,
                inference-count: inference-count
            }
        )
        
        (ok usage-id)
    )
)

;; Transfer model ownership
(define-public (transfer-ownership
    (model-id (buff 32))
    (new-owner principal)
    )
    (let (
        (model-info (unwrap! (map-get? models { model-id: model-id }) ERR_MODEL_NOT_FOUND))
        (transfer-lock (map-get? transfer-locks { model-id: model-id }))
    )
        (asserts! (is-eq (get owner model-info) tx-sender) ERR_UNAUTHORIZED)
        (asserts! (not (is-eq tx-sender new-owner)) ERR_INVALID_PARAMETERS)
        
        ;; Check if transfer is locked
        (match transfer-lock
            lock-info
                (asserts! (< (get locked-until lock-info) stacks-block-height) ERR_TRANSFER_LOCKED)
            true
        )
        
        ;; Update ownership
        (map-set models
            { model-id: model-id }
            (merge model-info { 
                owner: new-owner,
                last-updated: stacks-block-height
            })
        )
        
        (ok true)
    )
)

;; Challenge model ownership
(define-public (challenge-ownership
    (model-id (buff 32))
    (challenge-type uint)
    (evidence-hash (buff 32))
    (stake-amount uint)
    )
    (let (
        (model-info (unwrap! (map-get? models { model-id: model-id }) ERR_MODEL_NOT_FOUND))
        (challenge-id (increment-challenge-id))
        (min-stake (var-get min-challenge-stake))
    )
        (asserts! (not (is-eq (get owner model-info) tx-sender)) ERR_UNAUTHORIZED)
        (asserts! (>= stake-amount min-stake) ERR_INSUFFICIENT_PAYMENT)
        (asserts! (is-eq (get status model-info) STATUS_ACTIVE) ERR_INVALID_PARAMETERS)
        
        ;; Transfer stake
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        ;; Create challenge
        (map-set challenges
            { challenge-id: challenge-id }
            {
                model-id: model-id,
                challenger: tx-sender,
                challenge-type: challenge-type,
                evidence-hash: evidence-hash,
                stake-amount: stake-amount,
                challenge-block: stacks-block-height,
                resolution-block: u0,
                status: STATUS_ACTIVE
            }
        )
        
        ;; Update model status
        (map-set models
            { model-id: model-id }
            (merge model-info { status: STATUS_CHALLENGED })
        )
        
        (ok challenge-id)
    )
)

;; Read-only functions

(define-read-only (get-model-info (model-id (buff 32)))
    (map-get? models { model-id: model-id })
)

(define-read-only (get-license-terms (model-id (buff 32)))
    (map-get? model-licenses { model-id: model-id })
)

(define-read-only (get-ownership-proof (model-id (buff 32)))
    (map-get? ownership-proofs { model-id: model-id })
)

(define-read-only (get-usage-record (model-id (buff 32)) (user principal) (usage-id uint))
    (map-get? usage-records { model-id: model-id, user: user, usage-id: usage-id })
)

(define-read-only (get-challenge-info (challenge-id uint))
    (map-get? challenges { challenge-id: challenge-id })
)

(define-read-only (is-model-owner-check (model-id (buff 32)) (user principal))
    (is-model-owner model-id user)
)

(define-read-only (verify-ownership (model-id (buff 32)) (owner principal))
    (match (map-get? models { model-id: model-id })
        model-info (is-eq (get owner model-info) owner)
        false
    )
)

(define-read-only (get-total-models)
    (var-get total-models-registered)
)

(define-read-only (get-platform-settings)
    {
        platform-fee-rate: (var-get platform-fee-rate),
        challenge-period: (var-get challenge-period),
        min-challenge-stake: (var-get min-challenge-stake)
    }
)

;; title: model-proof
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

