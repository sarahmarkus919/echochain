;; EchoChain Story Archive Contract
;; Preserves oral histories with immutable timestamps and integrity verification

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-STORY-NOT-FOUND (err u101))
(define-constant ERR-INVALID-STORY (err u102))
(define-constant ERR-STORY-EXISTS (err u103))
(define-constant ERR-INVALID-HASH (err u104))
(define-constant ERR-ACCESS-DENIED (err u105))
(define-constant ERR-STORY-ARCHIVED (err u106))
(define-constant ERR-INVALID-CATEGORY (err u107))
(define-constant ERR-TOO_MANY_TAGS (err u108))

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-STORY-TITLE u200)
(define-constant MAX-STORY-CONTENT u2000)
(define-constant MAX-STORY-SUMMARY u500)
(define-constant MAX-TAGS u10)
(define-constant MAX-TAG-LENGTH u50)
(define-constant HASH-LENGTH u32)

;; Story categories
(define-constant CATEGORY-PERSONAL "personal")
(define-constant CATEGORY-CULTURAL "cultural")
(define-constant CATEGORY-HISTORICAL "historical")
(define-constant CATEGORY-FAMILY "family")
(define-constant CATEGORY-COMMUNITY "community")
(define-constant CATEGORY-TRADITIONAL "traditional")
(define-constant CATEGORY-TESTIMONIAL "testimonial")

;; Data storage
(define-data-var next-story-id uint u1)
(define-data-var total-stories uint u0)
(define-data-var archive-active bool true)
(define-data-var archive-name (string-ascii 100) "EchoChain Oral History Archive")

;; Story data structure
(define-map stories
  { id: uint }
  {
    storyteller: principal,
    title: (string-ascii 200),
    content: (string-ascii 2000),
    summary: (string-ascii 500),
    category: (string-ascii 20),
    language: (string-ascii 10),
    content-hash: (buff 32),
    timestamp: uint,
    block-height: uint,
    verified: bool,
    archived: bool,
    public: bool,
    version: uint
  }
)

;; Story tags for categorization
(define-map story-tags
  { story-id: uint, tag-index: uint }
  { tag: (string-ascii 50) }
)

;; Storyteller profiles
(define-map storytellers
  { address: principal }
  {
    name: (string-ascii 100),
    registered-at: uint,
    total-stories: uint,
    verified-storyteller: bool,
    reputation-score: uint
  }
)

;; Story integrity verification
(define-map story-integrity
  { story-id: uint }
  {
    original-hash: (buff 32),
    verification-count: uint,
    last-verified: uint,
    integrity-score: uint
  }
)

;; Story access permissions
(define-map story-permissions
  { story-id: uint, accessor: principal }
  { can-read: bool, can-update: bool, granted-at: uint }
)

;; Archive statistics
(define-map archive-stats
  { key: (string-ascii 20) }
  { value: uint }
)

;; Initialize archive statistics
(map-set archive-stats { key: "total-storytellers" } { value: u0 })
(map-set archive-stats { key: "verified-stories" } { value: u0 })
(map-set archive-stats { key: "public-stories" } { value: u0 })

;; Register as a storyteller
(define-public (register-storyteller (name (string-ascii 100)))
  (let (
    (caller tx-sender)
    (current-height stacks-block-height)
  )
    (asserts! (> (len name) u0) ERR-INVALID-STORY)
    (asserts! (is-none (map-get? storytellers { address: caller })) ERR-STORY-EXISTS)
    
    (map-set storytellers
      { address: caller }
      {
        name: name,
        registered-at: current-height,
        total-stories: u0,
        verified-storyteller: false,
        reputation-score: u100
      }
    )
    
    ;; Update archive statistics
    (let (
      (current-count (get value (unwrap-panic (map-get? archive-stats { key: "total-storytellers" }))))
    )
      (map-set archive-stats { key: "total-storytellers" } { value: (+ current-count u1) })
    )
    
    (ok true)
  )
)

;; Submit a new story to the archive
(define-public (submit-story 
  (title (string-ascii 200))
  (content (string-ascii 2000))
  (summary (string-ascii 500))
  (category (string-ascii 20))
  (language (string-ascii 10))
  (content-hash (buff 32))
  (is-public bool)
)
  (let (
    (story-id (var-get next-story-id))
    (caller tx-sender)
    (current-height stacks-block-height)
    (storyteller (map-get? storytellers { address: caller }))
  )
    (asserts! (var-get archive-active) ERR-UNAUTHORIZED)
    (asserts! (is-some storyteller) ERR-UNAUTHORIZED)
    (asserts! (> (len title) u0) ERR-INVALID-STORY)
    (asserts! (> (len content) u0) ERR-INVALID-STORY)
    (asserts! (is-eq (len content-hash) HASH-LENGTH) ERR-INVALID-HASH)
    (asserts! (is-valid-category category) ERR-INVALID-CATEGORY)
    
    ;; Store the story
    (map-set stories
      { id: story-id }
      {
        storyteller: caller,
        title: title,
        content: content,
        summary: summary,
        category: category,
        language: language,
        content-hash: content-hash,
        timestamp: current-height,
        block-height: current-height,
        verified: false,
        archived: false,
        public: is-public,
        version: u1
      }
    )
    
    ;; Initialize integrity tracking
    (map-set story-integrity
      { story-id: story-id }
      {
        original-hash: content-hash,
        verification-count: u0,
        last-verified: current-height,
        integrity-score: u100
      }
    )
    
    ;; Update storyteller statistics
    (let (
      (current-storyteller (unwrap-panic storyteller))
      (new-story-count (+ (get total-stories current-storyteller) u1))
    )
      (map-set storytellers
        { address: caller }
        (merge current-storyteller { total-stories: new-story-count })
      )
    )
    
    ;; Update archive counters
    (var-set next-story-id (+ story-id u1))
    (var-set total-stories (+ (var-get total-stories) u1))
    
    ;; Update public story statistics if applicable
    (if is-public
      (let (
        (public-count (get value (unwrap-panic (map-get? archive-stats { key: "public-stories" }))))
      )
        (map-set archive-stats { key: "public-stories" } { value: (+ public-count u1) })
      )
      true
    )
    
    (ok story-id)
  )
)

;; Add tags to a story
(define-public (add-story-tags (story-id uint) (tag-0 (optional (string-ascii 50))) (tag-1 (optional (string-ascii 50))) (tag-2 (optional (string-ascii 50))) (tag-3 (optional (string-ascii 50))) (tag-4 (optional (string-ascii 50))))
  (let (
    (caller tx-sender)
    (story (unwrap! (map-get? stories { id: story-id }) ERR-STORY-NOT-FOUND))
  )
    (asserts! (is-eq caller (get storyteller story)) ERR-ACCESS-DENIED)
    (asserts! (not (get archived story)) ERR-STORY-ARCHIVED)
    
    ;; Add tags if provided
    (if (is-some tag-0)
      (map-set story-tags { story-id: story-id, tag-index: u0 } { tag: (unwrap-panic tag-0) })
      true
    )
    (if (is-some tag-1)
      (map-set story-tags { story-id: story-id, tag-index: u1 } { tag: (unwrap-panic tag-1) })
      true
    )
    (if (is-some tag-2)
      (map-set story-tags { story-id: story-id, tag-index: u2 } { tag: (unwrap-panic tag-2) })
      true
    )
    (if (is-some tag-3)
      (map-set story-tags { story-id: story-id, tag-index: u3 } { tag: (unwrap-panic tag-3) })
      true
    )
    (if (is-some tag-4)
      (map-set story-tags { story-id: story-id, tag-index: u4 } { tag: (unwrap-panic tag-4) })
      true
    )
    
    (ok true)
  )
)

;; Verify story content integrity
(define-public (verify-story (story-id uint) (provided-hash (buff 32)))
  (let (
    (story (unwrap! (map-get? stories { id: story-id }) ERR-STORY-NOT-FOUND))
    (integrity (unwrap! (map-get? story-integrity { story-id: story-id }) ERR-STORY-NOT-FOUND))
    (current-height stacks-block-height)
  )
    (asserts! (is-eq provided-hash (get content-hash story)) ERR-INVALID-HASH)
    
    ;; Update integrity tracking
    (map-set story-integrity
      { story-id: story-id }
      (merge integrity {
        verification-count: (+ (get verification-count integrity) u1),
        last-verified: current-height
      })
    )
    
    ;; Mark story as verified if not already
    (if (not (get verified story))
      (begin
        (map-set stories
          { id: story-id }
          (merge story { verified: true })
        )
        
        ;; Update verified stories count
        (let (
          (verified-count (get value (unwrap-panic (map-get? archive-stats { key: "verified-stories" }))))
        )
          (map-set archive-stats { key: "verified-stories" } { value: (+ verified-count u1) })
        )
      )
      true
    )
    
    (ok true)
  )
)

;; Archive a story (make it permanently immutable)
(define-public (archive-story (story-id uint))
  (let (
    (caller tx-sender)
    (story (unwrap! (map-get? stories { id: story-id }) ERR-STORY-NOT-FOUND))
  )
    (asserts! (or
      (is-eq caller (get storyteller story))
      (is-eq caller CONTRACT-OWNER)
    ) ERR-ACCESS-DENIED)
    (asserts! (get verified story) ERR-UNAUTHORIZED)
    
    (map-set stories
      { id: story-id }
      (merge story { archived: true })
    )
    
    (ok true)
  )
)

;; Update story (only if not archived)
(define-public (update-story 
  (story-id uint)
  (title (string-ascii 200))
  (content (string-ascii 2000))
  (summary (string-ascii 500))
  (new-content-hash (buff 32))
)
  (let (
    (caller tx-sender)
    (story (unwrap! (map-get? stories { id: story-id }) ERR-STORY-NOT-FOUND))
  )
    (asserts! (is-eq caller (get storyteller story)) ERR-ACCESS-DENIED)
    (asserts! (not (get archived story)) ERR-STORY-ARCHIVED)
    (asserts! (> (len title) u0) ERR-INVALID-STORY)
    (asserts! (> (len content) u0) ERR-INVALID-STORY)
    (asserts! (is-eq (len new-content-hash) HASH-LENGTH) ERR-INVALID-HASH)
    
    (map-set stories
      { id: story-id }
      (merge story {
        title: title,
        content: content,
        summary: summary,
        content-hash: new-content-hash,
        verified: false,
        version: (+ (get version story) u1)
      })
    )
    
    ;; Reset integrity tracking for updated content
    (map-set story-integrity
      { story-id: story-id }
      {
        original-hash: new-content-hash,
        verification-count: u0,
        last-verified: stacks-block-height,
        integrity-score: u100
      }
    )
    
    (ok true)
  )
)

;; Validate story category
(define-private (is-valid-category (category (string-ascii 20)))
  (or
    (is-eq category CATEGORY-PERSONAL)
    (or (is-eq category CATEGORY-CULTURAL)
    (or (is-eq category CATEGORY-HISTORICAL)
    (or (is-eq category CATEGORY-FAMILY)
    (or (is-eq category CATEGORY-COMMUNITY)
    (or (is-eq category CATEGORY-TRADITIONAL)
        (is-eq category CATEGORY-TESTIMONIAL)
    ))))))
)

;; Read-only functions

;; Get story details
(define-read-only (get-story (story-id uint))
  (map-get? stories { id: story-id })
)

;; Get storyteller information
(define-read-only (get-storyteller (address principal))
  (map-get? storytellers { address: address })
)

;; Get story integrity information
(define-read-only (get-story-integrity (story-id uint))
  (map-get? story-integrity { story-id: story-id })
)

;; Get story tags
(define-read-only (get-story-tags (story-id uint))
  (let (
    (tags (list
      (map-get? story-tags { story-id: story-id, tag-index: u0 })
      (map-get? story-tags { story-id: story-id, tag-index: u1 })
      (map-get? story-tags { story-id: story-id, tag-index: u2 })
      (map-get? story-tags { story-id: story-id, tag-index: u3 })
      (map-get? story-tags { story-id: story-id, tag-index: u4 })
      (map-get? story-tags { story-id: story-id, tag-index: u5 })
      (map-get? story-tags { story-id: story-id, tag-index: u6 })
      (map-get? story-tags { story-id: story-id, tag-index: u7 })
      (map-get? story-tags { story-id: story-id, tag-index: u8 })
      (map-get? story-tags { story-id: story-id, tag-index: u9 })
    ))
  )
    tags
  )
)

;; Get archive statistics
(define-read-only (get-archive-stats)
  {
    total-stories: (var-get total-stories),
    next-story-id: (var-get next-story-id),
    archive-active: (var-get archive-active),
    archive-name: (var-get archive-name),
    total-storytellers: (get value (default-to { value: u0 } (map-get? archive-stats { key: "total-storytellers" }))),
    verified-stories: (get value (default-to { value: u0 } (map-get? archive-stats { key: "verified-stories" }))),
    public-stories: (get value (default-to { value: u0 } (map-get? archive-stats { key: "public-stories" })))
  }
)

;; Check if story is public
(define-read-only (is-story-public (story-id uint))
  (match (map-get? stories { id: story-id })
    story (get public story)
    false
  )
)

;; Admin functions

;; Toggle archive status
(define-public (toggle-archive-status)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set archive-active (not (var-get archive-active)))
    (ok (var-get archive-active))
  )
)

;; Verify a storyteller (admin only)
(define-public (verify-storyteller (storyteller-address principal))
  (let (
    (storyteller (unwrap! (map-get? storytellers { address: storyteller-address }) ERR-STORY-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set storytellers
      { address: storyteller-address }
      (merge storyteller { verified-storyteller: true })
    )
    
    (ok true)
  )
)

