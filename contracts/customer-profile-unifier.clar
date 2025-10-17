;; Customer Profile Unifier Contract
;; Unifies customer data from multiple sources, creates comprehensive profiles,
;; manages data quality, tracks customer interactions, and enables personalized experiences

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PROFILE_NOT_FOUND (err u101))
(define-constant ERR_INVALID_DATA_SOURCE (err u102))
(define-constant ERR_DUPLICATE_PROFILE (err u103))
(define-constant ERR_INVALID_CUSTOMER_ID (err u104))
(define-constant ERR_MERGE_FAILED (err u105))
(define-constant ERR_DATA_QUALITY_CHECK_FAILED (err u106))
(define-constant ERR_INVALID_INTERACTION_TYPE (err u107))
(define-constant ERR_INVALID_PREFERENCE (err u108))

;; Data Variables
(define-data-var next-customer-id uint u1)
(define-data-var next-interaction-id uint u1)
(define-data-var total-profiles uint u0)
(define-data-var total-interactions uint u0)

;; Data Maps
(define-map customer-profiles
  { customer-id: uint }
  {
    email: (string-ascii 256),
    name: (string-utf8 128),
    phone: (string-ascii 20),
    status: (string-ascii 20),
    created-at: uint,
    last-updated: uint,
    data-sources: (list 10 (string-ascii 50)),
    quality-score: uint,
    profile-completeness: uint,
    is-merged: bool,
    primary-profile: bool
  }
)

(define-map customer-interactions
  { interaction-id: uint }
  {
    customer-id: uint,
    interaction-type: (string-ascii 50),
    channel: (string-ascii 30),
    timestamp: uint,
    data-source: (string-ascii 50),
    interaction-value: uint,
    metadata: (string-utf8 256)
  }
)

(define-map customer-preferences
  { customer-id: uint }
  {
    communication-channel: (string-ascii 30),
    product-categories: (list 5 (string-ascii 50)),
    marketing-consent: bool,
    personalization-level: uint,
    frequency-preference: (string-ascii 20)
  }
)

(define-map data-source-mapping
  { source-id: (string-ascii 50) }
  {
    source-name: (string-ascii 100),
    is-active: bool,
    trust-score: uint,
    last-sync: uint,
    total-records: uint
  }
)

(define-map profile-merge-history
  { merge-id: uint }
  {
    primary-customer-id: uint,
    merged-customer-id: uint,
    merge-timestamp: uint,
    merge-reason: (string-ascii 100),
    confidence-score: uint
  }
)

(define-map email-to-customer
  { email: (string-ascii 256) }
  { customer-id: uint }
)

;; Private Functions

(define-private (calculate-quality-score 
  (email (string-ascii 256)) 
  (name (string-utf8 128)) 
  (phone (string-ascii 20))
  (data-sources (list 10 (string-ascii 50))))
  (let (
    (email-score (if (> (len email) u0) u25 u0))
    (name-score (if (> (len name) u0) u25 u0))
    (phone-score (if (> (len phone) u0) u25 u0))
    (sources-score (if (>= (len data-sources) u2) u25 u0))
  )
    (+ email-score name-score phone-score sources-score)
  )
)

(define-private (calculate-completeness-score 
  (email (string-ascii 256)) 
  (name (string-utf8 128)) 
  (phone (string-ascii 20)))
  (let (
    (has-email (> (len email) u0))
    (has-name (> (len name) u0))
    (has-phone (> (len phone) u0))
    (filled-fields (+ (if has-email u1 u0) (if has-name u1 u0) (if has-phone u1 u0)))
  )
    (* filled-fields u33) ;; Each field contributes ~33% to completeness
  )
)

(define-private (is-valid-email (email (string-ascii 256)))
  (and 
    (> (len email) u5)
    (is-some (index-of email "@"))
  )
)

(define-private (is-valid-phone (phone (string-ascii 20)))
  (and 
    (>= (len phone) u10)
    (<= (len phone) u20)
  )
)

(define-private (validate-data-quality 
  (email (string-ascii 256)) 
  (name (string-utf8 128)) 
  (phone (string-ascii 20)))
  (and
    (if (> (len email) u0) (is-valid-email email) true)
    (if (> (len phone) u0) (is-valid-phone phone) true)
    (> (len name) u0)
  )
)

;; Public Functions

;; Initialize a data source
(define-public (register-data-source 
  (source-id (string-ascii 50))
  (source-name (string-ascii 100))
  (trust-score uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= trust-score u100) ERR_INVALID_DATA_SOURCE)
    (map-set data-source-mapping
      { source-id: source-id }
      {
        source-name: source-name,
        is-active: true,
        trust-score: trust-score,
        last-sync: stacks-block-height,
        total-records: u0
      }
    )
    (ok true)
  )
)

;; Create a new customer profile
(define-public (create-customer-profile 
  (email (string-ascii 256))
  (name (string-utf8 128))
  (phone (string-ascii 20))
  (data-sources (list 10 (string-ascii 50))))
  (let (
    (customer-id (var-get next-customer-id))
    (current-time stacks-block-height)
    (quality-score (calculate-quality-score email name phone data-sources))
    (completeness-score (calculate-completeness-score email name phone))
  )
    (asserts! (validate-data-quality email name phone) ERR_DATA_QUALITY_CHECK_FAILED)
    (asserts! (is-none (map-get? email-to-customer { email: email })) ERR_DUPLICATE_PROFILE)
    
    (map-set customer-profiles
      { customer-id: customer-id }
      {
        email: email,
        name: name,
        phone: phone,
        status: "active",
        created-at: current-time,
        last-updated: current-time,
        data-sources: data-sources,
        quality-score: quality-score,
        profile-completeness: completeness-score,
        is-merged: false,
        primary-profile: true
      }
    )
    
    (map-set email-to-customer { email: email } { customer-id: customer-id })
    
    (var-set next-customer-id (+ customer-id u1))
    (var-set total-profiles (+ (var-get total-profiles) u1))
    
    (ok customer-id)
  )
)

;; Update customer profile
(define-public (update-customer-profile 
  (customer-id uint)
  (email (string-ascii 256))
  (name (string-utf8 128))
  (phone (string-ascii 20))
  (data-sources (list 10 (string-ascii 50))))
  (let (
    (profile (unwrap! (map-get? customer-profiles { customer-id: customer-id }) ERR_PROFILE_NOT_FOUND))
    (quality-score (calculate-quality-score email name phone data-sources))
    (completeness-score (calculate-completeness-score email name phone))
  )
    (asserts! (validate-data-quality email name phone) ERR_DATA_QUALITY_CHECK_FAILED)
    
    ;; Update email mapping if email changed
    (if (not (is-eq email (get email profile)))
      (begin
        (map-delete email-to-customer { email: (get email profile) })
        (map-set email-to-customer { email: email } { customer-id: customer-id })
      )
      true
    )
    
    (map-set customer-profiles
      { customer-id: customer-id }
      (merge profile {
        email: email,
        name: name,
        phone: phone,
        last-updated: stacks-block-height,
        data-sources: data-sources,
        quality-score: quality-score,
        profile-completeness: completeness-score
      })
    )
    
    (ok true)
  )
)

;; Record customer interaction
(define-public (record-interaction 
  (customer-id uint)
  (interaction-type (string-ascii 50))
  (channel (string-ascii 30))
  (data-source (string-ascii 50))
  (interaction-value uint)
  (metadata (string-utf8 256)))
  (let (
    (interaction-id (var-get next-interaction-id))
    (profile (unwrap! (map-get? customer-profiles { customer-id: customer-id }) ERR_PROFILE_NOT_FOUND))
  )
    (asserts! (or 
      (is-eq interaction-type "purchase")
      (is-eq interaction-type "page_view")
      (is-eq interaction-type "email_open")
      (is-eq interaction-type "click")
      (is-eq interaction-type "support_ticket")
    ) ERR_INVALID_INTERACTION_TYPE)
    
    (map-set customer-interactions
      { interaction-id: interaction-id }
      {
        customer-id: customer-id,
        interaction-type: interaction-type,
        channel: channel,
        timestamp: stacks-block-height,
        data-source: data-source,
        interaction-value: interaction-value,
        metadata: metadata
      }
    )
    
    (var-set next-interaction-id (+ interaction-id u1))
    (var-set total-interactions (+ (var-get total-interactions) u1))
    
    (ok interaction-id)
  )
)

;; Set customer preferences
(define-public (set-customer-preferences 
  (customer-id uint)
  (communication-channel (string-ascii 30))
  (product-categories (list 5 (string-ascii 50)))
  (marketing-consent bool)
  (personalization-level uint)
  (frequency-preference (string-ascii 20)))
  (begin
    (asserts! (is-some (map-get? customer-profiles { customer-id: customer-id })) ERR_PROFILE_NOT_FOUND)
    (asserts! (<= personalization-level u10) ERR_INVALID_PREFERENCE)
    
    (map-set customer-preferences
      { customer-id: customer-id }
      {
        communication-channel: communication-channel,
        product-categories: product-categories,
        marketing-consent: marketing-consent,
        personalization-level: personalization-level,
        frequency-preference: frequency-preference
      }
    )
    
    (ok true)
  )
)

;; Merge customer profiles
(define-public (merge-customer-profiles 
  (primary-customer-id uint)
  (secondary-customer-id uint)
  (merge-reason (string-ascii 100))
  (confidence-score uint))
  (let (
    (primary-profile (unwrap! (map-get? customer-profiles { customer-id: primary-customer-id }) ERR_PROFILE_NOT_FOUND))
    (secondary-profile (unwrap! (map-get? customer-profiles { customer-id: secondary-customer-id }) ERR_PROFILE_NOT_FOUND))
    (merge-id (var-get next-interaction-id)) ;; Reuse counter
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= confidence-score u100) ERR_MERGE_FAILED)
    (asserts! (not (is-eq primary-customer-id secondary-customer-id)) ERR_MERGE_FAILED)
    
    ;; Mark secondary profile as merged
    (map-set customer-profiles
      { customer-id: secondary-customer-id }
      (merge secondary-profile {
        status: "merged",
        is-merged: true,
        primary-profile: false,
        last-updated: stacks-block-height
      })
    )
    
    ;; Record merge history
    (map-set profile-merge-history
      { merge-id: merge-id }
      {
        primary-customer-id: primary-customer-id,
        merged-customer-id: secondary-customer-id,
        merge-timestamp: stacks-block-height,
        merge-reason: merge-reason,
        confidence-score: confidence-score
      }
    )
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-customer-profile (customer-id uint))
  (map-get? customer-profiles { customer-id: customer-id })
)

(define-read-only (get-customer-by-email (email (string-ascii 256)))
  (match (map-get? email-to-customer { email: email })
    customer-record (get-customer-profile (get customer-id customer-record))
    none
  )
)

(define-read-only (get-customer-interactions (interaction-id uint))
  (map-get? customer-interactions { interaction-id: interaction-id })
)

(define-read-only (get-customer-preferences (customer-id uint))
  (map-get? customer-preferences { customer-id: customer-id })
)

(define-read-only (get-data-source (source-id (string-ascii 50)))
  (map-get? data-source-mapping { source-id: source-id })
)

(define-read-only (get-merge-history (merge-id uint))
  (map-get? profile-merge-history { merge-id: merge-id })
)

(define-read-only (get-total-profiles)
  (var-get total-profiles)
)

(define-read-only (get-total-interactions)
  (var-get total-interactions)
)

(define-read-only (get-next-customer-id)
  (var-get next-customer-id)
)
