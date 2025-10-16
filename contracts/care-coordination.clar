;; Care Coordination Contract
;; Manages senior care plan creation, provider coordination, family involvement,
;; caregiver scheduling, service delivery tracking, and care quality monitoring

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_INPUT (err u103))
(define-constant ERR_INSUFFICIENT_PERMISSIONS (err u104))

;; Care status types
(define-constant CARE_STATUS_PENDING u1)
(define-constant CARE_STATUS_ACTIVE u2)
(define-constant CARE_STATUS_COMPLETED u3)
(define-constant CARE_STATUS_CANCELLED u4)

;; Provider status types
(define-constant PROVIDER_STATUS_ACTIVE u1)
(define-constant PROVIDER_STATUS_SUSPENDED u2)

;; Data Variables
(define-data-var next-senior-id uint u1)
(define-data-var next-provider-id uint u1)
(define-data-var next-care-plan-id uint u1)
(define-data-var next-service-id uint u1)
(define-data-var contract-paused bool false)

;; Data Maps - Senior Registry
(define-map seniors
  { senior-id: uint }
  {
    wallet: principal,
    name: (string-utf8 50),
    age: uint,
    emergency-contact: (string-utf8 100),
    medical-conditions: (string-utf8 200),
    care-preferences: (string-utf8 200),
    family-members: (list 10 principal),
    registration-date: uint,
    active: bool
  }
)

;; Data Maps - Provider Registry
(define-map providers
  { provider-id: uint }
  {
    wallet: principal,
    name: (string-utf8 50),
    license-number: (string-utf8 30),
    specialties: (string-utf8 100),
    rating: uint,
    total-services: uint,
    status: uint,
    registration-date: uint
  }
)

;; Data Maps - Care Plans
(define-map care-plans
  { care-plan-id: uint }
  {
    senior-id: uint,
    provider-id: uint,
    plan-type: (string-utf8 30),
    description: (string-utf8 300),
    start-date: uint,
    end-date: uint,
    frequency: uint,
    special-instructions: (string-utf8 200),
    status: uint,
    created-by: principal,
    created-at: uint
  }
)

;; Data Maps - Service Records
(define-map service-records
  { service-id: uint }
  {
    care-plan-id: uint,
    senior-id: uint,
    provider-id: uint,
    service-type: (string-utf8 50),
    scheduled-time: uint,
    actual-time: (optional uint),
    duration: uint,
    notes: (string-utf8 300),
    quality-rating: (optional uint),
    status: uint,
    completed-by: (optional principal)
  }
)

;; Data Maps - Quality Monitoring
(define-map quality-reports
  { report-id: uint }
  {
    senior-id: uint,
    provider-id: uint,
    care-plan-id: uint,
    overall-rating: uint,
    timeliness-score: uint,
    care-quality-score: uint,
    communication-score: uint,
    comments: (string-utf8 500),
    reported-by: principal,
    report-date: uint
  }
)

;; Authorization Maps
(define-map senior-wallet-to-id principal uint)
(define-map provider-wallet-to-id principal uint)
(define-map family-access { senior-id: uint, family-member: principal } bool)
(define-map admin-privileges principal bool)

;; Public Functions

;; Register a new senior in the system
(define-public (register-senior
  (name (string-utf8 50))
  (age uint)
  (emergency-contact (string-utf8 100))
  (medical-conditions (string-utf8 200))
  (care-preferences (string-utf8 200))
  (family-members (list 10 principal))
)
  (let
    (
      (senior-id (var-get next-senior-id))
      (current-block (+ burn-block-height u1))
    )
    ;; Check if senior is already registered
    (asserts! (is-none (map-get? senior-wallet-to-id tx-sender)) ERR_ALREADY_EXISTS)
    
    ;; Register senior
    (map-set seniors
      { senior-id: senior-id }
      {
        wallet: tx-sender,
        name: name,
        age: age,
        emergency-contact: emergency-contact,
        medical-conditions: medical-conditions,
        care-preferences: care-preferences,
        family-members: family-members,
        registration-date: current-block,
        active: true
      }
    )
    
    ;; Set wallet mapping
    (map-set senior-wallet-to-id tx-sender senior-id)
    
    ;; Grant family access
    (family-access-grant family-members senior-id)
    
    ;; Increment ID counter
    (var-set next-senior-id (+ senior-id u1))
    
    (ok senior-id)
  )
)

;; Register a care provider
(define-public (register-provider
  (name (string-utf8 50))
  (license-number (string-utf8 30))
  (specialties (string-utf8 100))
)
  (let
    (
      (provider-id (var-get next-provider-id))
      (current-block (+ burn-block-height u1))
    )
    ;; Check if provider is already registered
    (asserts! (is-none (map-get? provider-wallet-to-id tx-sender)) ERR_ALREADY_EXISTS)
    
    ;; Register provider
    (map-set providers
      { provider-id: provider-id }
      {
        wallet: tx-sender,
        name: name,
        license-number: license-number,
        specialties: specialties,
        rating: u5,
        total-services: u0,
        status: PROVIDER_STATUS_ACTIVE,
        registration-date: current-block
      }
    )
    
    ;; Set wallet mapping
    (map-set provider-wallet-to-id tx-sender provider-id)
    
    ;; Increment ID counter
    (var-set next-provider-id (+ provider-id u1))
    
    (ok provider-id)
  )
)

;; Create a comprehensive care plan
(define-public (create-care-plan
  (senior-id uint)
  (provider-id uint)
  (plan-type (string-utf8 30))
  (description (string-utf8 300))
  (start-date uint)
  (end-date uint)
  (frequency uint)
  (special-instructions (string-utf8 200))
)
  (let
    (
      (care-plan-id (var-get next-care-plan-id))
      (current-block (+ burn-block-height u1))
    )
    ;; Verify senior and provider exist
    (asserts! (is-some (map-get? seniors { senior-id: senior-id })) ERR_NOT_FOUND)
    (asserts! (is-some (map-get? providers { provider-id: provider-id })) ERR_NOT_FOUND)
    
    ;; Check authorization (provider, admin, or family member)
    (asserts! (or
      (is-eq tx-sender (get wallet (unwrap! (map-get? providers { provider-id: provider-id }) ERR_NOT_FOUND)))
      (default-to false (map-get? admin-privileges tx-sender))
      (default-to false (map-get? family-access { senior-id: senior-id, family-member: tx-sender }))
    ) ERR_UNAUTHORIZED)
    
    ;; Create care plan
    (map-set care-plans
      { care-plan-id: care-plan-id }
      {
        senior-id: senior-id,
        provider-id: provider-id,
        plan-type: plan-type,
        description: description,
        start-date: start-date,
        end-date: end-date,
        frequency: frequency,
        special-instructions: special-instructions,
        status: CARE_STATUS_PENDING,
        created-by: tx-sender,
        created-at: current-block
      }
    )
    
    ;; Increment ID counter
    (var-set next-care-plan-id (+ care-plan-id u1))
    
    (ok care-plan-id)
  )
)

;; Schedule a care service
(define-public (schedule-service
  (care-plan-id uint)
  (service-type (string-utf8 50))
  (scheduled-time uint)
  (duration uint)
  (notes (string-utf8 300))
)
  (let
    (
      (service-id (var-get next-service-id))
      (care-plan (unwrap! (map-get? care-plans { care-plan-id: care-plan-id }) ERR_NOT_FOUND))
    )
    ;; Check authorization
    (asserts! (or
      (is-eq tx-sender (get wallet (unwrap! (map-get? providers { provider-id: (get provider-id care-plan) }) ERR_NOT_FOUND)))
      (default-to false (map-get? admin-privileges tx-sender))
    ) ERR_UNAUTHORIZED)
    
    ;; Create service record
    (map-set service-records
      { service-id: service-id }
      {
        care-plan-id: care-plan-id,
        senior-id: (get senior-id care-plan),
        provider-id: (get provider-id care-plan),
        service-type: service-type,
        scheduled-time: scheduled-time,
        actual-time: none,
        duration: duration,
        notes: notes,
        quality-rating: none,
        status: CARE_STATUS_PENDING,
        completed-by: none
      }
    )
    
    ;; Increment ID counter
    (var-set next-service-id (+ service-id u1))
    
    (ok service-id)
  )
)

;; Update care service status and completion
(define-public (update-care-status
  (service-id uint)
  (new-status uint)
  (actual-time (optional uint))
  (completion-notes (string-utf8 300))
)
  (let
    (
      (service-record (unwrap! (map-get? service-records { service-id: service-id }) ERR_NOT_FOUND))
    )
    ;; Check authorization (must be assigned provider)
    (asserts! (is-eq tx-sender (get wallet (unwrap! (map-get? providers { provider-id: (get provider-id service-record) }) ERR_NOT_FOUND))) ERR_UNAUTHORIZED)
    
    ;; Update service record
    (map-set service-records
      { service-id: service-id }
      (merge service-record
        {
          status: new-status,
          actual-time: actual-time,
          notes: completion-notes,
          completed-by: (some tx-sender)
        }
      )
    )
    
    ;; Update provider's total services if completed
    (if (is-eq new-status CARE_STATUS_COMPLETED)
      (let
        (
          (provider-data (unwrap! (map-get? providers { provider-id: (get provider-id service-record) }) ERR_NOT_FOUND))
        )
        (map-set providers
          { provider-id: (get provider-id service-record) }
          (merge provider-data { total-services: (+ (get total-services provider-data) u1) })
        )
        (ok true)
      )
      (ok true)
    )
  )
)

;; Monitor and report care quality
(define-public (monitor-quality
  (senior-id uint)
  (provider-id uint)
  (care-plan-id uint)
  (overall-rating uint)
  (timeliness-score uint)
  (care-quality-score uint)
  (communication-score uint)
  (comments (string-utf8 500))
)
  (let
    (
      (report-id (+ (+ senior-id provider-id) care-plan-id))
      (current-block (+ burn-block-height u1))
    )
    ;; Check authorization (family member or admin)
    (asserts! (or
      (default-to false (map-get? family-access { senior-id: senior-id, family-member: tx-sender }))
      (default-to false (map-get? admin-privileges tx-sender))
    ) ERR_UNAUTHORIZED)
    
    ;; Create quality report
    (map-set quality-reports
      { report-id: report-id }
      {
        senior-id: senior-id,
        provider-id: provider-id,
        care-plan-id: care-plan-id,
        overall-rating: overall-rating,
        timeliness-score: timeliness-score,
        care-quality-score: care-quality-score,
        communication-score: communication-score,
        comments: comments,
        reported-by: tx-sender,
        report-date: current-block
      }
    )
    
    (ok report-id)
  )
)

;; Read-Only Functions

;; Get senior information
(define-read-only (get-senior (senior-id uint))
  (map-get? seniors { senior-id: senior-id })
)

;; Get provider information
(define-read-only (get-provider (provider-id uint))
  (map-get? providers { provider-id: provider-id })
)

;; Get care plan details
(define-read-only (get-care-plan (care-plan-id uint))
  (map-get? care-plans { care-plan-id: care-plan-id })
)

;; Get service record
(define-read-only (get-service-record (service-id uint))
  (map-get? service-records { service-id: service-id })
)

;; Get quality report
(define-read-only (get-quality-report (report-id uint))
  (map-get? quality-reports { report-id: report-id })
)

;; Check if caller has family access to senior
(define-read-only (has-family-access (senior-id uint))
  (default-to false (map-get? family-access { senior-id: senior-id, family-member: tx-sender }))
)

;; Get senior ID from wallet
(define-read-only (get-senior-id-by-wallet (wallet principal))
  (map-get? senior-wallet-to-id wallet)
)

;; Get provider ID from wallet
(define-read-only (get-provider-id-by-wallet (wallet principal))
  (map-get? provider-wallet-to-id wallet)
)

;; Private Functions

;; Helper function to grant family access
(define-private (family-access-grant (family-members (list 10 principal)) (senior-id uint))
  (fold set-family-access-for-member family-members senior-id)
)

;; Helper function to set access for individual family member
(define-private (set-family-access-for-member (family-member principal) (senior-id uint))
  (begin
    (map-set family-access { senior-id: senior-id, family-member: family-member } true)
    senior-id
  )
)

