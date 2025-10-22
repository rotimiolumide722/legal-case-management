;; Legal Case Management Platform - Case Tracker Contract
;; title: case-tracker
;; version: 1.0.0
;; summary: Tracks legal case progress and milestone completion with billing automation
;; description: This contract manages legal case lifecycles, milestone tracking, billable time logging,
;;             and document verification for transparent case management and billing.

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-CASE-NOT-FOUND (err u101))
(define-constant ERR-INVALID-STATUS (err u102))
(define-constant ERR-MILESTONE-NOT-FOUND (err u103))
(define-constant ERR-ALREADY-COMPLETED (err u104))
(define-constant ERR-INVALID-RATE (err u105))
(define-constant ERR-DOCUMENT-EXISTS (err u106))

;; Case status constants
(define-constant STATUS-FILED u1)
(define-constant STATUS-DISCOVERY u2)
(define-constant STATUS-NEGOTIATION u3)
(define-constant STATUS-TRIAL u4)
(define-constant STATUS-APPEAL u5)
(define-constant STATUS-SETTLED u6)
(define-constant STATUS-DISMISSED u7)
(define-constant STATUS-CLOSED u8)

;; Milestone type constants
(define-constant MILESTONE-FILING u1)
(define-constant MILESTONE-DISCOVERY-DEADLINE u2)
(define-constant MILESTONE-MOTION-HEARING u3)
(define-constant MILESTONE-TRIAL-DATE u4)
(define-constant MILESTONE-VERDICT u5)
(define-constant MILESTONE-SETTLEMENT u6)

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var next-case-id uint u1)
(define-data-var next-milestone-id uint u1)
(define-data-var next-time-entry-id uint u1)
(define-data-var total-cases uint u0)
(define-data-var total-billable-hours uint u0)
(define-data-var registration-fee uint u1000000) ;; 1 STX

;; Case registry
(define-map cases
  { case-id: uint }
  {
    case-number: (string-ascii 50),
    case-title: (string-ascii 200),
    client: principal,
    attorney: principal,
    status: uint,
    filing-date: uint,
    last-updated: uint,
    total-billed: uint,
    total-paid: uint,
    hourly-rate: uint,
    case-type: (string-ascii 50),
    court: (string-ascii 100)
  }
)

;; Milestone tracking
(define-map milestones
  { milestone-id: uint }
  {
    case-id: uint,
    milestone-type: uint,
    description: (string-ascii 200),
    due-date: uint,
    completed-date: (optional uint),
    completed-by: (optional principal),
    is-completed: bool,
    notes: (string-ascii 300)
  }
)

;; Billable time entries
(define-map time-entries
  { entry-id: uint }
  {
    case-id: uint,
    attorney: principal,
    activity: (string-ascii 200),
    hours: uint,
    rate: uint,
    amount: uint,
    entry-date: uint,
    is-billed: bool,
    is-paid: bool
  }
)

;; Document hash storage
(define-map documents
  { case-id: uint, document-hash: (buff 32) }
  {
    document-name: (string-ascii 100),
    uploaded-by: principal,
    upload-date: uint,
    document-type: (string-ascii 50),
    is-verified: bool
  }
)

;; Case milestones index
(define-map case-milestone-count
  { case-id: uint }
  { count: uint }
)

;; Authorized attorneys
(define-map authorized-attorneys
  { attorney: principal }
  { authorized: bool, bar-number: (string-ascii 50) }
)

;; Public function: Register a new case
(define-public (register-case 
                (case-number (string-ascii 50))
                (case-title (string-ascii 200))
                (client principal)
                (attorney principal)
                (hourly-rate uint)
                (case-type (string-ascii 50))
                (court (string-ascii 100)))
  (let
    (
      (case-id (var-get next-case-id))
    )
    (asserts! (or (is-eq tx-sender attorney) (is-eq tx-sender (var-get contract-owner))) ERR-NOT-AUTHORIZED)
    (asserts! (> hourly-rate u0) ERR-INVALID-RATE)
    
    ;; Pay registration fee
    (try! (stx-transfer? (var-get registration-fee) tx-sender (as-contract tx-sender)))
    
    ;; Register case
    (map-set cases
      { case-id: case-id }
      {
        case-number: case-number,
        case-title: case-title,
        client: client,
        attorney: attorney,
        status: STATUS-FILED,
        filing-date: block-height,
        last-updated: block-height,
        total-billed: u0,
        total-paid: u0,
        hourly-rate: hourly-rate,
        case-type: case-type,
        court: court
      }
    )
    
    ;; Initialize milestone count
    (map-set case-milestone-count
      { case-id: case-id }
      { count: u0 }
    )
    
    ;; Update counters
    (var-set next-case-id (+ case-id u1))
    (var-set total-cases (+ (var-get total-cases) u1))
    
    (ok case-id)
  )
)

;; Public function: Add milestone to case
(define-public (add-milestone 
                (case-id uint)
                (milestone-type uint)
                (description (string-ascii 200))
                (due-date uint)
                (notes (string-ascii 300)))
  (let
    (
      (case-data (unwrap! (map-get? cases { case-id: case-id }) ERR-CASE-NOT-FOUND))
      (milestone-id (var-get next-milestone-id))
      (current-count (default-to { count: u0 } (map-get? case-milestone-count { case-id: case-id })))
    )
    
    (asserts! (or (is-eq tx-sender (get attorney case-data))
                  (is-eq tx-sender (var-get contract-owner))) ERR-NOT-AUTHORIZED)
    
    ;; Add milestone
    (map-set milestones
      { milestone-id: milestone-id }
      {
        case-id: case-id,
        milestone-type: milestone-type,
        description: description,
        due-date: due-date,
        completed-date: none,
        completed-by: none,
        is-completed: false,
        notes: notes
      }
    )
    
    ;; Update milestone count
    (map-set case-milestone-count
      { case-id: case-id }
      { count: (+ (get count current-count) u1) }
    )
    
    (var-set next-milestone-id (+ milestone-id u1))
    (ok milestone-id)
  )
)

;; Public function: Complete milestone
(define-public (complete-milestone 
                (milestone-id uint))
  (let
    (
      (milestone-data (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
      (case-data (unwrap! (map-get? cases { case-id: (get case-id milestone-data) }) ERR-CASE-NOT-FOUND))
    )
    
    (asserts! (or (is-eq tx-sender (get attorney case-data))
                  (is-eq tx-sender (var-get contract-owner))) ERR-NOT-AUTHORIZED)
    (asserts! (not (get is-completed milestone-data)) ERR-ALREADY-COMPLETED)
    
    ;; Mark milestone complete
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone-data {
        is-completed: true,
        completed-date: (some block-height),
        completed-by: (some tx-sender)
      })
    )
    
    ;; Update case
    (map-set cases
      { case-id: (get case-id milestone-data) }
      (merge case-data { last-updated: block-height })
    )
    
    (ok true)
  )
)

;; Public function: Log billable time
(define-public (log-billable-time 
                (case-id uint)
                (activity (string-ascii 200))
                (hours uint))
  (let
    (
      (case-data (unwrap! (map-get? cases { case-id: case-id }) ERR-CASE-NOT-FOUND))
      (entry-id (var-get next-time-entry-id))
      (rate (get hourly-rate case-data))
      (amount (* hours rate))
    )
    
    (asserts! (is-eq tx-sender (get attorney case-data)) ERR-NOT-AUTHORIZED)
    (asserts! (> hours u0) ERR-INVALID-RATE)
    
    ;; Log time entry
    (map-set time-entries
      { entry-id: entry-id }
      {
        case-id: case-id,
        attorney: tx-sender,
        activity: activity,
        hours: hours,
        rate: rate,
        amount: amount,
        entry-date: block-height,
        is-billed: false,
        is-paid: false
      }
    )
    
    ;; Update case billing
    (map-set cases
      { case-id: case-id }
      (merge case-data {
        total-billed: (+ (get total-billed case-data) amount),
        last-updated: block-height
      })
    )
    
    ;; Update totals
    (var-set total-billable-hours (+ (var-get total-billable-hours) hours))
    (var-set next-time-entry-id (+ entry-id u1))
    
    (ok entry-id)
  )
)

;; Public function: Update case status
(define-public (update-case-status 
                (case-id uint)
                (new-status uint))
  (let
    (
      (case-data (unwrap! (map-get? cases { case-id: case-id }) ERR-CASE-NOT-FOUND))
    )
    
    (asserts! (or (is-eq tx-sender (get attorney case-data))
                  (is-eq tx-sender (var-get contract-owner))) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)
    
    ;; Update status
    (map-set cases
      { case-id: case-id }
      (merge case-data {
        status: new-status,
        last-updated: block-height
      })
    )
    
    (ok true)
  )
)

;; Public function: Verify and store document hash
(define-public (store-document 
                (case-id uint)
                (document-hash (buff 32))
                (document-name (string-ascii 100))
                (document-type (string-ascii 50)))
  (let
    (
      (case-data (unwrap! (map-get? cases { case-id: case-id }) ERR-CASE-NOT-FOUND))
      (doc-key { case-id: case-id, document-hash: document-hash })
    )
    
    (asserts! (or (is-eq tx-sender (get attorney case-data))
                  (is-eq tx-sender (get client case-data))) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? documents doc-key)) ERR-DOCUMENT-EXISTS)
    
    ;; Store document
    (map-set documents
      doc-key
      {
        document-name: document-name,
        uploaded-by: tx-sender,
        upload-date: block-height,
        document-type: document-type,
        is-verified: true
      }
    )
    
    (ok true)
  )
)

;; Public function: Record payment
(define-public (record-payment 
                (case-id uint)
                (amount uint))
  (let
    (
      (case-data (unwrap! (map-get? cases { case-id: case-id }) ERR-CASE-NOT-FOUND))
    )
    
    (asserts! (is-eq tx-sender (get client case-data)) ERR-NOT-AUTHORIZED)
    
    ;; Update payment
    (map-set cases
      { case-id: case-id }
      (merge case-data {
        total-paid: (+ (get total-paid case-data) amount),
        last-updated: block-height
      })
    )
    
    (ok true)
  )
)

;; Public function: Authorize attorney
(define-public (authorize-attorney 
                (attorney principal)
                (bar-number (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    
    (map-set authorized-attorneys
      { attorney: attorney }
      { authorized: true, bar-number: bar-number }
    )
    
    (ok true)
  )
)

;; Read-only function: Get case information
(define-read-only (get-case-info (case-id uint))
  (map-get? cases { case-id: case-id })
)

;; Read-only function: Get milestone information
(define-read-only (get-milestone-info (milestone-id uint))
  (map-get? milestones { milestone-id: milestone-id })
)

;; Read-only function: Get time entry
(define-read-only (get-time-entry (entry-id uint))
  (map-get? time-entries { entry-id: entry-id })
)

;; Read-only function: Get document verification
(define-read-only (verify-document (case-id uint) (document-hash (buff 32)))
  (map-get? documents { case-id: case-id, document-hash: document-hash })
)

;; Read-only function: Get case milestone count
(define-read-only (get-milestone-count (case-id uint))
  (default-to { count: u0 } (map-get? case-milestone-count { case-id: case-id }))
)

;; Read-only function: Check if attorney is authorized
(define-read-only (is-authorized-attorney (attorney principal))
  (default-to false 
    (get authorized (map-get? authorized-attorneys { attorney: attorney }))
  )
)

;; Read-only function: Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-cases: (var-get total-cases),
    next-case-id: (var-get next-case-id),
    total-billable-hours: (var-get total-billable-hours),
    registration-fee: (var-get registration-fee),
    contract-owner: (var-get contract-owner)
  }
)

;; Read-only function: Calculate case balance
(define-read-only (get-case-balance (case-id uint))
  (let
    (
      (case-data (map-get? cases { case-id: case-id }))
    )
    (match case-data
      case-info
        (ok {
          total-billed: (get total-billed case-info),
          total-paid: (get total-paid case-info),
          balance-due: (if (> (get total-billed case-info) (get total-paid case-info))
                          (- (get total-billed case-info) (get total-paid case-info))
                          u0)
        })
      ERR-CASE-NOT-FOUND
    )
  )
)

;; Private function: Validate case status
(define-private (is-valid-status (status uint))
  (and (>= status STATUS-FILED) (<= status STATUS-CLOSED))
)
