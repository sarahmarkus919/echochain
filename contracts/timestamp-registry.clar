;; EchoChain Timestamp Registry Contract
;; Immutable timestamp registration and validation for oral history preservation

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-TIMESTAMP-EXISTS (err u201))
(define-constant ERR-INVALID-TIMESTAMP (err u202))
(define-constant ERR-TIMESTAMP-NOT-FOUND (err u203))
(define-constant ERR-INVALID-HASH (err u204))
(define-constant ERR-VALIDATION-FAILED (err u205))
(define-constant ERR-REGISTRY-LOCKED (err u206))
(define-constant ERR-INVALID-WITNESS (err u207))
(define-constant ERR-DUPLICATE-WITNESS (err u208))

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant HASH-LENGTH u32)
(define-constant MAX-WITNESSES u5)
(define-constant MIN-WITNESSES u1)
(define-constant VALIDATION-THRESHOLD u3)
(define-constant MAX-DESCRIPTION u300)

;; Registry status
(define-constant STATUS-PENDING "pending")
(define-constant STATUS-VALIDATED "validated")
(define-constant STATUS-DISPUTED "disputed")
(define-constant STATUS-ARCHIVED "archived")

;; Data storage
(define-data-var next-timestamp-id uint u1)
(define-data-var registry-active bool true)
(define-data-var total-timestamps uint u0)
(define-data-var total-validations uint u0)
(define-data-var registry-name (string-ascii 100) "EchoChain Timestamp Registry")

;; Timestamp registry entries
(define-map timestamps
  { id: uint }
  {
    submitter: principal,
    content-hash: (buff 32),
    description: (string-ascii 300),
    block-height: uint,
    timestamp: uint,
    status: (string-ascii 10),
    validation-score: uint,
    witness-count: uint,
    story-reference: (optional uint),
    archived: bool
  }
)

;; Witness validations for timestamps
(define-map timestamp-witnesses
  { timestamp-id: uint, witness: principal }
  {
    validation-hash: (buff 32),
    validated-at: uint,
    witness-reputation: uint,
    validation-confidence: uint
  }
)

;; Validator profiles and reputation
(define-map validators
  { address: principal }
  {
    name: (string-ascii 100),
    registered-at: uint,
    total-validations: uint,
    successful-validations: uint,
    reputation-score: uint,
    active: bool
  }
)

;; Cross-reference links between timestamps
(define-map timestamp-links
  { from-timestamp: uint, to-timestamp: uint }
  {
    link-type: (string-ascii 20),
    created-at: uint,
    verified: bool
  }
)

;; Historical audit trail
(define-map audit-trail
  { timestamp-id: uint, event-index: uint }
  {
    event-type: (string-ascii 20),
    actor: principal,
    event-data: (string-ascii 200),
    block-height: uint
  }
)

;; Registry statistics
(define-map registry-stats
  { key: (string-ascii 30) }
  { value: uint }
)

;; Initialize registry statistics
(map-set registry-stats { key: "total-validators" } { value: u0 })
(map-set registry-stats { key: "pending-timestamps" } { value: u0 })
(map-set registry-stats { key: "validated-timestamps" } { value: u0 })
(map-set registry-stats { key: "disputed-timestamps" } { value: u0 })

;; Register as a validator
(define-public (register-validator (name (string-ascii 100)))
  (let (
    (caller tx-sender)
    (current-height stacks-block-height)
  )
    (asserts! (> (len name) u0) ERR-INVALID-TIMESTAMP)
    (asserts! (is-none (map-get? validators { address: caller })) ERR-TIMESTAMP-EXISTS)
    
    (map-set validators
      { address: caller }
      {
        name: name,
        registered-at: current-height,
        total-validations: u0,
        successful-validations: u0,
        reputation-score: u100,
        active: true
      }
    )
    
    ;; Update validator count
    (let (
      (current-count (get value (unwrap-panic (map-get? registry-stats { key: "total-validators" }))))
    )
      (map-set registry-stats { key: "total-validators" } { value: (+ current-count u1) })
    )
    
    (ok true)
  )
)

;; Register a new timestamp
(define-public (register-timestamp 
  (content-hash (buff 32))
  (description (string-ascii 300))
  (story-reference (optional uint))
)
  (let (
    (timestamp-id (var-get next-timestamp-id))
    (caller tx-sender)
    (current-height stacks-block-height)
  )
    (asserts! (var-get registry-active) ERR-REGISTRY-LOCKED)
    (asserts! (is-eq (len content-hash) HASH-LENGTH) ERR-INVALID-HASH)
    (asserts! (> (len description) u0) ERR-INVALID-TIMESTAMP)
    (asserts! (<= (len description) MAX-DESCRIPTION) ERR-INVALID-TIMESTAMP)
    
    ;; Store the timestamp entry
    (map-set timestamps
      { id: timestamp-id }
      {
        submitter: caller,
        content-hash: content-hash,
        description: description,
        block-height: current-height,
        timestamp: current-height,
        status: STATUS-PENDING,
        validation-score: u0,
        witness-count: u0,
        story-reference: story-reference,
        archived: false
      }
    )
    
    ;; Add initial audit trail entry
    (map-set audit-trail
      { timestamp-id: timestamp-id, event-index: u0 }
      {
        event-type: "registered",
        actor: caller,
        event-data: "Timestamp registered",
        block-height: current-height
      }
    )
    
    ;; Update counters
    (var-set next-timestamp-id (+ timestamp-id u1))
    (var-set total-timestamps (+ (var-get total-timestamps) u1))
    
    ;; Update pending timestamps count
    (let (
      (pending-count (get value (unwrap-panic (map-get? registry-stats { key: "pending-timestamps" }))))
    )
      (map-set registry-stats { key: "pending-timestamps" } { value: (+ pending-count u1) })
    )
    
    (ok timestamp-id)
  )
)

;; Validate a timestamp as a witness
(define-public (validate-timestamp 
  (timestamp-id uint)
  (validation-hash (buff 32))
  (confidence uint)
)
  (let (
    (caller tx-sender)
    (current-height stacks-block-height)
    (timestamp (unwrap! (map-get? timestamps { id: timestamp-id }) ERR-TIMESTAMP-NOT-FOUND))
    (validator (unwrap! (map-get? validators { address: caller }) ERR-UNAUTHORIZED))
  )
    (asserts! (get active validator) ERR-UNAUTHORIZED)
    (asserts! (is-eq (len validation-hash) HASH-LENGTH) ERR-INVALID-HASH)
    (asserts! (<= confidence u100) ERR-INVALID-TIMESTAMP)
    (asserts! (not (get archived timestamp)) ERR-REGISTRY-LOCKED)
    (asserts! (is-none (map-get? timestamp-witnesses { timestamp-id: timestamp-id, witness: caller })) ERR-DUPLICATE-WITNESS)
    
    ;; Record witness validation
    (map-set timestamp-witnesses
      { timestamp-id: timestamp-id, witness: caller }
      {
        validation-hash: validation-hash,
        validated-at: current-height,
        witness-reputation: (get reputation-score validator),
        validation-confidence: confidence
      }
    )
    
    ;; Update timestamp witness count and validation score
    (let (
      (new-witness-count (+ (get witness-count timestamp) u1))
      (new-validation-score (+ (get validation-score timestamp) confidence))
    )
      (map-set timestamps
        { id: timestamp-id }
        (merge timestamp {
          witness-count: new-witness-count,
          validation-score: new-validation-score
        })
      )
      
      ;; Check if validation threshold is met
      (if (>= new-witness-count VALIDATION-THRESHOLD)
        (begin
          (map-set timestamps
            { id: timestamp-id }
            (merge timestamp {
              status: STATUS-VALIDATED,
              witness-count: new-witness-count,
              validation-score: new-validation-score
            })
          )
          
          ;; Update statistics
          (let (
            (validated-count (get value (unwrap-panic (map-get? registry-stats { key: "validated-timestamps" }))))
            (pending-count (get value (unwrap-panic (map-get? registry-stats { key: "pending-timestamps" }))))
          )
            (map-set registry-stats { key: "validated-timestamps" } { value: (+ validated-count u1) })
            (map-set registry-stats { key: "pending-timestamps" } { value: (- pending-count u1) })
          )
        )
        true
      )
    )
    
    ;; Update validator statistics
    (map-set validators
      { address: caller }
      (merge validator {
        total-validations: (+ (get total-validations validator) u1),
        successful-validations: (+ (get successful-validations validator) u1)
      })
    )
    
    ;; Add audit trail entry
    (unwrap-panic (add-audit-entry timestamp-id "validated" caller "Timestamp validated by witness"))
    
    (var-set total-validations (+ (var-get total-validations) u1))
    (ok true)
  )
)

;; Create a link between timestamps
(define-public (create-timestamp-link 
  (from-timestamp uint)
  (to-timestamp uint)
  (link-type (string-ascii 20))
)
  (let (
    (caller tx-sender)
    (current-height stacks-block-height)
    (from-ts (unwrap! (map-get? timestamps { id: from-timestamp }) ERR-TIMESTAMP-NOT-FOUND))
    (to-ts (unwrap! (map-get? timestamps { id: to-timestamp }) ERR-TIMESTAMP-NOT-FOUND))
  )
    (asserts! (or
      (is-eq caller (get submitter from-ts))
      (is-eq caller (get submitter to-ts))
      (is-eq caller CONTRACT-OWNER)
    ) ERR-UNAUTHORIZED)
    
    (map-set timestamp-links
      { from-timestamp: from-timestamp, to-timestamp: to-timestamp }
      {
        link-type: link-type,
        created-at: current-height,
        verified: false
      }
    )
    
    (ok true)
  )
)

;; Dispute a timestamp validation
(define-public (dispute-timestamp (timestamp-id uint) (reason (string-ascii 200)))
  (let (
    (caller tx-sender)
    (current-height stacks-block-height)
    (timestamp (unwrap! (map-get? timestamps { id: timestamp-id }) ERR-TIMESTAMP-NOT-FOUND))
    (validator (unwrap! (map-get? validators { address: caller }) ERR-UNAUTHORIZED))
  )
    (asserts! (get active validator) ERR-UNAUTHORIZED)
    (asserts! (not (get archived timestamp)) ERR-REGISTRY-LOCKED)
    (asserts! (> (len reason) u0) ERR-INVALID-TIMESTAMP)
    
    (map-set timestamps
      { id: timestamp-id }
      (merge timestamp { status: STATUS-DISPUTED })
    )
    
    ;; Update disputed timestamp count
    (let (
      (disputed-count (get value (unwrap-panic (map-get? registry-stats { key: "disputed-timestamps" }))))
    )
      (map-set registry-stats { key: "disputed-timestamps" } { value: (+ disputed-count u1) })
    )
    
    ;; Add audit trail entry
    (unwrap-panic (add-audit-entry timestamp-id "disputed" caller reason))
    
    (ok true)
  )
)

;; Archive a timestamp (make it immutable)
(define-public (archive-timestamp (timestamp-id uint))
  (let (
    (caller tx-sender)
    (timestamp (unwrap! (map-get? timestamps { id: timestamp-id }) ERR-TIMESTAMP-NOT-FOUND))
  )
    (asserts! (or
      (is-eq caller (get submitter timestamp))
      (is-eq caller CONTRACT-OWNER)
    ) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status timestamp) STATUS-VALIDATED) ERR-VALIDATION-FAILED)
    
    (map-set timestamps
      { id: timestamp-id }
      (merge timestamp { 
        status: STATUS-ARCHIVED,
        archived: true
      })
    )
    
    ;; Add audit trail entry
    (unwrap-panic (add-audit-entry timestamp-id "archived" caller "Timestamp archived"))
    
    (ok true)
  )
)

;; Helper function to add audit trail entries
(define-private (add-audit-entry (timestamp-id uint) (event-type (string-ascii 20)) (actor principal) (event-data (string-ascii 200)))
  (let (
    (current-height stacks-block-height)
    ;; Count existing audit entries (simplified - in production would track this properly)
    (event-index u1) ;; Simplified for this example
  )
    (map-set audit-trail
      { timestamp-id: timestamp-id, event-index: event-index }
      {
        event-type: event-type,
        actor: actor,
        event-data: event-data,
        block-height: current-height
      }
    )
    (ok true)
  )
)

;; Read-only functions

;; Get timestamp details
(define-read-only (get-timestamp (timestamp-id uint))
  (map-get? timestamps { id: timestamp-id })
)

;; Get validator information
(define-read-only (get-validator (address principal))
  (map-get? validators { address: address })
)

;; Get witness validation for a timestamp
(define-read-only (get-witness-validation (timestamp-id uint) (witness principal))
  (map-get? timestamp-witnesses { timestamp-id: timestamp-id, witness: witness })
)

;; Get timestamp link information
(define-read-only (get-timestamp-link (from-timestamp uint) (to-timestamp uint))
  (map-get? timestamp-links { from-timestamp: from-timestamp, to-timestamp: to-timestamp })
)

;; Get audit trail entry
(define-read-only (get-audit-entry (timestamp-id uint) (event-index uint))
  (map-get? audit-trail { timestamp-id: timestamp-id, event-index: event-index })
)

;; Verify timestamp content hash
(define-read-only (verify-timestamp-hash (timestamp-id uint) (provided-hash (buff 32)))
  (match (map-get? timestamps { id: timestamp-id })
    timestamp (is-eq (get content-hash timestamp) provided-hash)
    false
  )
)

;; Check if timestamp is validated
(define-read-only (is-timestamp-validated (timestamp-id uint))
  (match (map-get? timestamps { id: timestamp-id })
    timestamp (is-eq (get status timestamp) STATUS-VALIDATED)
    false
  )
)

;; Get registry statistics
(define-read-only (get-registry-stats)
  {
    total-timestamps: (var-get total-timestamps),
    total-validations: (var-get total-validations),
    next-timestamp-id: (var-get next-timestamp-id),
    registry-active: (var-get registry-active),
    registry-name: (var-get registry-name),
    total-validators: (get value (default-to { value: u0 } (map-get? registry-stats { key: "total-validators" }))),
    pending-timestamps: (get value (default-to { value: u0 } (map-get? registry-stats { key: "pending-timestamps" }))),
    validated-timestamps: (get value (default-to { value: u0 } (map-get? registry-stats { key: "validated-timestamps" }))),
    disputed-timestamps: (get value (default-to { value: u0 } (map-get? registry-stats { key: "disputed-timestamps" })))
  }
)

;; Get validation score for a timestamp
(define-read-only (get-validation-score (timestamp-id uint))
  (match (map-get? timestamps { id: timestamp-id })
    timestamp (ok {
      validation-score: (get validation-score timestamp),
      witness-count: (get witness-count timestamp),
      status: (get status timestamp)
    })
    ERR-TIMESTAMP-NOT-FOUND
  )
)

;; Admin functions

;; Toggle registry status
(define-public (toggle-registry-status)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set registry-active (not (var-get registry-active)))
    (ok (var-get registry-active))
  )
)

;; Update validator status (admin only)
(define-public (update-validator-status (validator-address principal) (active bool))
  (let (
    (validator (unwrap! (map-get? validators { address: validator-address }) ERR-TIMESTAMP-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set validators
      { address: validator-address }
      (merge validator { active: active })
    )
    
    (ok true)
  )
)

