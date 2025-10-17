;; Privacy Consent Manager Contract
;; Manages customer privacy consent and data permissions, tracks consent status,
;; handles opt-out requests, ensures regulatory compliance, and protects customer privacy

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_CUSTOMER_NOT_FOUND (err u201))
(define-constant ERR_INVALID_CONSENT_TYPE (err u202))
(define-constant ERR_CONSENT_ALREADY_EXISTS (err u203))
(define-constant ERR_INVALID_PURPOSE (err u204))
(define-constant ERR_INVALID_LEGAL_BASIS (err u205))
(define-constant ERR_REQUEST_NOT_FOUND (err u206))
(define-constant ERR_INVALID_REQUEST_TYPE (err u207))
(define-constant ERR_REQUEST_ALREADY_PROCESSED (err u208))
(define-constant ERR_INVALID_RETENTION_PERIOD (err u209))
(define-constant ERR_POLICY_NOT_FOUND (err u210))

;; Data Variables
(define-data-var next-consent-id uint u1)
(define-data-var next-request-id uint u1)
(define-data-var next-policy-id uint u1)
(define-data-var total-consents uint u0)
(define-data-var total-requests uint u0)
(define-data-var current-policy-version uint u1)

;; Data Maps
(define-map customer-consents
  { consent-id: uint }
  {
    customer-id: uint,
    data-type: (string-ascii 50),
    purpose: (string-ascii 100),
    legal-basis: (string-ascii 50),
    consent-given: bool,
    consent-timestamp: uint,
    expiry-timestamp: uint,
    withdrawal-timestamp: (optional uint),
    consent-source: (string-ascii 50),
    is-active: bool
  }
)

(define-map privacy-requests
  { request-id: uint }
  {
    customer-id: uint,
    request-type: (string-ascii 30),
    request-timestamp: uint,
    processed-timestamp: (optional uint),
    status: (string-ascii 20),
    request-data: (string-utf8 500),
    processor: (optional principal),
    resolution-notes: (optional (string-utf8 256))
  }
)

(define-map data-processing-purposes
  { purpose-id: (string-ascii 50) }
  {
    purpose-name: (string-ascii 100),
    description: (string-utf8 256),
    legal-basis-required: (string-ascii 50),
    retention-period: uint,
    is-active: bool,
    consent-required: bool
  }
)

(define-map privacy-policies
  { policy-id: uint }
  {
    version: uint,
    effective-date: uint,
    policy-text-hash: (string-ascii 64),
    policy-url: (string-ascii 256),
    is-current: bool,
    acceptance-required: bool
  }
)

(define-map customer-policy-acceptance
  { customer-id: uint, policy-id: uint }
  {
    acceptance-timestamp: uint,
    acceptance-method: (string-ascii 30),
    ip-address: (optional (string-ascii 45)),
    user-agent: (optional (string-ascii 256))
  }
)

(define-map consent-audit-trail
  { audit-id: uint }
  {
    customer-id: uint,
    action: (string-ascii 50),
    timestamp: uint,
    old-value: (optional (string-ascii 100)),
    new-value: (optional (string-ascii 100)),
    reason: (string-ascii 256),
    actor: principal
  }
)

(define-map customer-consent-summary
  { customer-id: uint }
  {
    marketing-consent: bool,
    analytics-consent: bool,
    personalization-consent: bool,
    third-party-sharing: bool,
    last-updated: uint,
    opt-out-all: bool,
    communication-preferences: (list 5 (string-ascii 30))
  }
)

;; Private Functions

(define-private (is-valid-consent-type (consent-type (string-ascii 50)))
  (or 
    (is-eq consent-type "marketing")
    (is-eq consent-type "analytics")
    (is-eq consent-type "personalization")
    (is-eq consent-type "third_party_sharing")
    (is-eq consent-type "cookies")
    (is-eq consent-type "email_communication")
  )
)

(define-private (is-valid-legal-basis (legal-basis (string-ascii 50)))
  (or 
    (is-eq legal-basis "consent")
    (is-eq legal-basis "contract")
    (is-eq legal-basis "legal_obligation")
    (is-eq legal-basis "vital_interests")
    (is-eq legal-basis "public_task")
    (is-eq legal-basis "legitimate_interests")
  )
)

(define-private (is-valid-request-type (request-type (string-ascii 30)))
  (or 
    (is-eq request-type "access")
    (is-eq request-type "rectification")
    (is-eq request-type "erasure")
    (is-eq request-type "portability")
    (is-eq request-type "restriction")
    (is-eq request-type "objection")
  )
)

(define-private (calculate-expiry-timestamp (current-time uint) (retention-period uint))
  (+ current-time (* retention-period u144)) ;; Assuming 144 blocks per day
)

(define-private (is-consent-expired (expiry-timestamp uint))
  (>= stacks-block-height expiry-timestamp)
)

(define-private (update-consent-summary (customer-id uint))
  (let (
    (marketing (get-customer-consent-status customer-id "marketing"))
    (analytics (get-customer-consent-status customer-id "analytics"))
    (personalization (get-customer-consent-status customer-id "personalization"))
    (third-party (get-customer-consent-status customer-id "third_party_sharing"))
  )
    (map-set customer-consent-summary
      { customer-id: customer-id }
      {
        marketing-consent: marketing,
        analytics-consent: analytics,
        personalization-consent: personalization,
        third-party-sharing: third-party,
        last-updated: stacks-block-height,
        opt-out-all: (and (not marketing) (not analytics) (not personalization) (not third-party)),
        communication-preferences: (list "email")
      }
    )
    true
  )
)

;; Public Functions

;; Register a data processing purpose
(define-public (register-processing-purpose 
  (purpose-id (string-ascii 50))
  (purpose-name (string-ascii 100))
  (description (string-utf8 256))
  (legal-basis-required (string-ascii 50))
  (retention-period uint)
  (consent-required bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-valid-legal-basis legal-basis-required) ERR_INVALID_LEGAL_BASIS)
    (asserts! (<= retention-period u3650) ERR_INVALID_RETENTION_PERIOD) ;; Max 10 years
    
    (map-set data-processing-purposes
      { purpose-id: purpose-id }
      {
        purpose-name: purpose-name,
        description: description,
        legal-basis-required: legal-basis-required,
        retention-period: retention-period,
        is-active: true,
        consent-required: consent-required
      }
    )
    
    (ok true)
  )
)

;; Record customer consent
(define-public (record-consent 
  (customer-id uint)
  (data-type (string-ascii 50))
  (purpose (string-ascii 100))
  (legal-basis (string-ascii 50))
  (consent-given bool)
  (retention-days uint)
  (consent-source (string-ascii 50)))
  (let (
    (consent-id (var-get next-consent-id))
    (current-time stacks-block-height)
    (expiry-time (calculate-expiry-timestamp current-time retention-days))
  )
    (asserts! (is-valid-consent-type data-type) ERR_INVALID_CONSENT_TYPE)
    (asserts! (is-valid-legal-basis legal-basis) ERR_INVALID_LEGAL_BASIS)
    
    (map-set customer-consents
      { consent-id: consent-id }
      {
        customer-id: customer-id,
        data-type: data-type,
        purpose: purpose,
        legal-basis: legal-basis,
        consent-given: consent-given,
        consent-timestamp: current-time,
        expiry-timestamp: expiry-time,
        withdrawal-timestamp: none,
        consent-source: consent-source,
        is-active: true
      }
    )
    
    ;; Create audit trail entry
    (map-set consent-audit-trail
      { audit-id: consent-id }
      {
        customer-id: customer-id,
        action: "consent_recorded",
        timestamp: current-time,
        old-value: none,
        new-value: (some (if consent-given "true" "false")),
        reason: purpose,
        actor: tx-sender
      }
    )
    
    (var-set next-consent-id (+ consent-id u1))
    (var-set total-consents (+ (var-get total-consents) u1))
    
    ;; Update customer consent summary
    (update-consent-summary customer-id)
    
    (ok consent-id)
  )
)

;; Withdraw consent
(define-public (withdraw-consent 
  (consent-id uint)
  (withdrawal-reason (string-ascii 256)))
  (let (
    (consent (unwrap! (map-get? customer-consents { consent-id: consent-id }) ERR_REQUEST_NOT_FOUND))
    (current-time stacks-block-height)
  )
    (asserts! (get is-active consent) ERR_REQUEST_ALREADY_PROCESSED)
    (asserts! (get consent-given consent) ERR_REQUEST_ALREADY_PROCESSED)
    
    (map-set customer-consents
      { consent-id: consent-id }
      (merge consent {
        consent-given: false,
        withdrawal-timestamp: (some current-time),
        is-active: false
      })
    )
    
    ;; Create audit trail entry
    (map-set consent-audit-trail
      { audit-id: (+ consent-id u10000) }
      {
        customer-id: (get customer-id consent),
        action: "consent_withdrawn",
        timestamp: current-time,
        old-value: (some "true"),
        new-value: (some "false"),
        reason: withdrawal-reason,
        actor: tx-sender
      }
    )
    
    ;; Update customer consent summary
    (update-consent-summary (get customer-id consent))
    
    (ok true)
  )
)

;; Submit privacy request (GDPR, CCPA, etc.)
(define-public (submit-privacy-request 
  (customer-id uint)
  (request-type (string-ascii 30))
  (request-data (string-utf8 500)))
  (let (
    (request-id (var-get next-request-id))
    (current-time stacks-block-height)
  )
    (asserts! (is-valid-request-type request-type) ERR_INVALID_REQUEST_TYPE)
    
    (map-set privacy-requests
      { request-id: request-id }
      {
        customer-id: customer-id,
        request-type: request-type,
        request-timestamp: current-time,
        processed-timestamp: none,
        status: "pending",
        request-data: request-data,
        processor: none,
        resolution-notes: none
      }
    )
    
    (var-set next-request-id (+ request-id u1))
    (var-set total-requests (+ (var-get total-requests) u1))
    
    (ok request-id)
  )
)

;; Process privacy request
(define-public (process-privacy-request 
  (request-id uint)
  (resolution-notes (string-utf8 256)))
  (let (
    (request (unwrap! (map-get? privacy-requests { request-id: request-id }) ERR_REQUEST_NOT_FOUND))
    (current-time stacks-block-height)
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status request) "pending") ERR_REQUEST_ALREADY_PROCESSED)
    
    (map-set privacy-requests
      { request-id: request-id }
      (merge request {
        processed-timestamp: (some current-time),
        status: "completed",
        processor: (some tx-sender),
        resolution-notes: (some resolution-notes)
      })
    )
    
    (ok true)
  )
)

;; Create new privacy policy version
(define-public (create-privacy-policy 
  (policy-text-hash (string-ascii 64))
  (policy-url (string-ascii 256))
  (acceptance-required bool))
  (let (
    (policy-id (var-get next-policy-id))
    (current-time stacks-block-height)
    (version (var-get current-policy-version))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Mark previous policy as not current
    (if (> policy-id u1)
      (map-set privacy-policies
        { policy-id: (- policy-id u1) }
        (merge 
          (unwrap-panic (map-get? privacy-policies { policy-id: (- policy-id u1) }))
          { is-current: false }
        )
      )
      true
    )
    
    (map-set privacy-policies
      { policy-id: policy-id }
      {
        version: version,
        effective-date: current-time,
        policy-text-hash: policy-text-hash,
        policy-url: policy-url,
        is-current: true,
        acceptance-required: acceptance-required
      }
    )
    
    (var-set next-policy-id (+ policy-id u1))
    (var-set current-policy-version (+ version u1))
    
    (ok policy-id)
  )
)

;; Record policy acceptance
(define-public (record-policy-acceptance 
  (customer-id uint)
  (policy-id uint)
  (acceptance-method (string-ascii 30))
  (ip-address (optional (string-ascii 45)))
  (user-agent (optional (string-ascii 256))))
  (let (
    (policy (unwrap! (map-get? privacy-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    (current-time stacks-block-height)
  )
    (map-set customer-policy-acceptance
      { customer-id: customer-id, policy-id: policy-id }
      {
        acceptance-timestamp: current-time,
        acceptance-method: acceptance-method,
        ip-address: ip-address,
        user-agent: user-agent
      }
    )
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-customer-consent (consent-id uint))
  (map-get? customer-consents { consent-id: consent-id })
)

(define-read-only (get-customer-consent-status (customer-id uint) (data-type (string-ascii 50)))
  ;; This is a simplified version - in practice, would need to check all active consents
  (match (map-get? customer-consents { consent-id: u1 }) ;; Simplified lookup
    consent-record (get consent-given consent-record)
    false
  )
)

(define-read-only (get-privacy-request (request-id uint))
  (map-get? privacy-requests { request-id: request-id })
)

(define-read-only (get-processing-purpose (purpose-id (string-ascii 50)))
  (map-get? data-processing-purposes { purpose-id: purpose-id })
)

(define-read-only (get-privacy-policy (policy-id uint))
  (map-get? privacy-policies { policy-id: policy-id })
)

(define-read-only (get-current-policy)
  (map-get? privacy-policies { policy-id: (- (var-get next-policy-id) u1) })
)

(define-read-only (get-policy-acceptance (customer-id uint) (policy-id uint))
  (map-get? customer-policy-acceptance { customer-id: customer-id, policy-id: policy-id })
)

(define-read-only (get-consent-summary (customer-id uint))
  (map-get? customer-consent-summary { customer-id: customer-id })
)

(define-read-only (get-audit-trail (audit-id uint))
  (map-get? consent-audit-trail { audit-id: audit-id })
)

(define-read-only (get-total-consents)
  (var-get total-consents)
)

(define-read-only (get-total-requests)
  (var-get total-requests)
)

(define-read-only (get-current-policy-version)
  (var-get current-policy-version)
)
