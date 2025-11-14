;; Carbon Offset Automated Payment Smart Contract
;; Manages verification and automated payments for carbon offset projects

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-amount (err u203))
(define-constant err-already-verified (err u204))
(define-constant err-not-verified (err u205))
(define-constant err-already-paid (err u206))
(define-constant err-insufficient-funds (err u207))
(define-constant err-invalid-status (err u208))
(define-constant err-verification-expired (err u209))
(define-constant err-not-verifier (err u210))
(define-constant err-project-inactive (err u211))
(define-constant err-milestone-not-ready (err u212))

;; Data Variables
(define-data-var next-project-id uint u1)
(define-data-var next-offset-id uint u1)
(define-data-var next-milestone-id uint u1)
(define-data-var contract-balance uint u0)
(define-data-var price-per-ton uint u1000000) ;; Price per ton of CO2 (in micro-STX)
(define-data-var verification-validity-period uint u15552000) ;; 180 days in seconds

;; Project status constants
(define-constant PROJECT-ACTIVE u1)
(define-constant PROJECT-SUSPENDED u2)
(define-constant PROJECT-COMPLETED u3)

;; Offset status constants
(define-constant OFFSET-PENDING u1)
(define-constant OFFSET-VERIFIED u2)
(define-constant OFFSET-REJECTED u3)
(define-constant OFFSET-PAID u4)

;; Milestone status constants
(define-constant MILESTONE-PENDING u1)
(define-constant MILESTONE-ACHIEVED u2)
(define-constant MILESTONE-VERIFIED u3)
(define-constant MILESTONE-PAID u4)

;; Data Maps

;; Carbon offset projects
(define-map projects
    uint
    {
        project-owner: principal,
        project-name: (string-ascii 100),
        location: (string-ascii 100),
        project-type: (string-ascii 50),
        total-offset-target: uint,
        total-offset-verified: uint,
        registration-time: uint,
        status: uint,
        total-payments-received: uint
    }
)

;; Carbon offset submissions
(define-map carbon-offsets
    uint
    {
        project-id: uint,
        submitter: principal,
        tons-co2: uint,
        verification-method: (string-ascii 100),
        submission-time: uint,
        verification-time: uint,
        verifier: (optional principal),
        status: uint,
        payment-amount: uint,
        evidence-hash: (string-ascii 64)
    }
)

;; Project milestones for staged payments
(define-map milestones
    uint
    {
        project-id: uint,
        milestone-description: (string-ascii 200),
        target-tons: uint,
        payment-amount: uint,
        deadline: uint,
        achievement-time: uint,
        verification-time: uint,
        status: uint
    }
)

;; Authorized verifiers
(define-map verifiers
    principal
    {
        authorized: bool,
        verification-count: uint,
        authorization-time: uint,
        specialization: (string-ascii 50)
    }
)

;; Project ownership mapping
(define-map user-projects
    principal
    (list 50 uint)
)

;; Project offsets mapping
(define-map project-offsets
    uint
    (list 100 uint)
)

;; Project milestones mapping
(define-map project-milestones
    uint
    (list 20 uint)
)

;; Verification history
(define-map verification-history
    { verifier: principal, offset-id: uint }
    {
        verification-time: uint,
        notes: (string-ascii 200),
        approved: bool
    }
)

;; Read-only functions

(define-read-only (get-project (project-id uint))
    (map-get? projects project-id)
)

(define-read-only (get-offset (offset-id uint))
    (map-get? carbon-offsets offset-id)
)

(define-read-only (get-milestone (milestone-id uint))
    (map-get? milestones milestone-id)
)

(define-read-only (get-verifier (verifier principal))
    (map-get? verifiers verifier)
)

(define-read-only (is-verifier (address principal))
    (match (map-get? verifiers address)
        verifier-info (get authorized verifier-info)
        false
    )
)

(define-read-only (get-user-projects (user principal))
    (default-to (list) (map-get? user-projects user))
)

(define-read-only (get-project-offsets (project-id uint))
    (default-to (list) (map-get? project-offsets project-id))
)

(define-read-only (get-project-milestones (project-id uint))
    (default-to (list) (map-get? project-milestones project-id))
)

(define-read-only (get-contract-balance)
    (var-get contract-balance)
)

(define-read-only (get-price-per-ton)
    (var-get price-per-ton)
)

(define-read-only (calculate-payment (tons uint))
    (* tons (var-get price-per-ton))
)

(define-read-only (get-verification-history (verifier principal) (offset-id uint))
    (map-get? verification-history { verifier: verifier, offset-id: offset-id })
)

;; Private functions

(define-private (add-project-to-user (user principal) (project-id uint))
    (let (
        (current-projects (get-user-projects user))
    )
        (map-set user-projects user 
            (unwrap-panic (as-max-len? (append current-projects project-id) u50)))
    )
)

(define-private (add-offset-to-project (project-id uint) (offset-id uint))
    (let (
        (current-offsets (get-project-offsets project-id))
    )
        (map-set project-offsets project-id 
            (unwrap-panic (as-max-len? (append current-offsets offset-id) u100)))
    )
)

(define-private (add-milestone-to-project (project-id uint) (milestone-id uint))
    (let (
        (current-milestones (get-project-milestones project-id))
    )
        (map-set project-milestones project-id 
            (unwrap-panic (as-max-len? (append current-milestones milestone-id) u20)))
    )
)

;; Public functions

;; Register a new carbon offset project
(define-public (register-project
    (project-name (string-ascii 100))
    (location (string-ascii 100))
    (project-type (string-ascii 50))
    (offset-target uint)
    (registration-time uint)
)
    (let (
        (project-id (var-get next-project-id))
    )
        (asserts! (> offset-target u0) err-invalid-amount)
        
        (map-set projects project-id {
            project-owner: tx-sender,
            project-name: project-name,
            location: location,
            project-type: project-type,
            total-offset-target: offset-target,
            total-offset-verified: u0,
            registration-time: registration-time,
            status: PROJECT-ACTIVE,
            total-payments-received: u0
        })
        
        (add-project-to-user tx-sender project-id)
        (var-set next-project-id (+ project-id u1))
        (ok project-id)
    )
)

;; Submit carbon offset for verification
(define-public (submit-offset
    (project-id uint)
    (tons-co2 uint)
    (verification-method (string-ascii 100))
    (evidence-hash (string-ascii 64))
    (submission-time uint)
)
    (let (
        (project (unwrap! (map-get? projects project-id) err-not-found))
        (offset-id (var-get next-offset-id))
    )
        (asserts! (is-eq tx-sender (get project-owner project)) err-unauthorized)
        (asserts! (is-eq (get status project) PROJECT-ACTIVE) err-project-inactive)
        (asserts! (> tons-co2 u0) err-invalid-amount)
        
        (map-set carbon-offsets offset-id {
            project-id: project-id,
            submitter: tx-sender,
            tons-co2: tons-co2,
            verification-method: verification-method,
            submission-time: submission-time,
            verification-time: u0,
            verifier: none,
            status: OFFSET-PENDING,
            payment-amount: u0,
            evidence-hash: evidence-hash
        })
        
        (add-offset-to-project project-id offset-id)
        (var-set next-offset-id (+ offset-id u1))
        (ok offset-id)
    )
)

;; Verify carbon offset (by authorized verifier)
(define-public (verify-offset
    (offset-id uint)
    (approved bool)
    (verification-time uint)
    (notes (string-ascii 200))
)
    (let (
        (offset (unwrap! (map-get? carbon-offsets offset-id) err-not-found))
        (verifier-info (unwrap! (map-get? verifiers tx-sender) err-not-verifier))
        (project (unwrap! (map-get? projects (get project-id offset)) err-not-found))
        (payment-amount (if approved (calculate-payment (get tons-co2 offset)) u0))
    )
        (asserts! (get authorized verifier-info) err-not-verifier)
        (asserts! (is-eq (get status offset) OFFSET-PENDING) err-already-verified)
        
        ;; Update offset status
        (map-set carbon-offsets offset-id (merge offset {
            status: (if approved OFFSET-VERIFIED OFFSET-REJECTED),
            verification-time: verification-time,
            verifier: (some tx-sender),
            payment-amount: payment-amount
        }))
        
        ;; Update project if approved
        (if approved
            (map-set projects (get project-id offset) (merge project {
                total-offset-verified: (+ (get total-offset-verified project) (get tons-co2 offset))
            }))
            true
        )
        
        ;; Record verification history
        (map-set verification-history 
            { verifier: tx-sender, offset-id: offset-id }
            {
                verification-time: verification-time,
                notes: notes,
                approved: approved
            }
        )
        
        ;; Update verifier count
        (map-set verifiers tx-sender (merge verifier-info {
            verification-count: (+ (get verification-count verifier-info) u1)
        }))
        
        (ok approved)
    )
)

;; Process payment for verified offset
(define-public (process-payment (offset-id uint))
    (let (
        (offset (unwrap! (map-get? carbon-offsets offset-id) err-not-found))
        (project (unwrap! (map-get? projects (get project-id offset)) err-not-found))
        (payment-amount (get payment-amount offset))
    )
        (asserts! (is-eq (get status offset) OFFSET-VERIFIED) err-not-verified)
        (asserts! (>= (var-get contract-balance) payment-amount) err-insufficient-funds)
        
        ;; Transfer payment
        (try! (as-contract (stx-transfer? payment-amount tx-sender (get submitter offset))))
        (var-set contract-balance (- (var-get contract-balance) payment-amount))
        
        ;; Update offset status
        (map-set carbon-offsets offset-id (merge offset {
            status: OFFSET-PAID
        }))
        
        ;; Update project total payments
        (map-set projects (get project-id offset) (merge project {
            total-payments-received: (+ (get total-payments-received project) payment-amount)
        }))
        
        (ok true)
    )
)

;; Create milestone for project
(define-public (create-milestone
    (project-id uint)
    (description (string-ascii 200))
    (target-tons uint)
    (payment-amount uint)
    (deadline uint)
)
    (let (
        (project (unwrap! (map-get? projects project-id) err-not-found))
        (milestone-id (var-get next-milestone-id))
    )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> target-tons u0) err-invalid-amount)
        (asserts! (> payment-amount u0) err-invalid-amount)
        
        (map-set milestones milestone-id {
            project-id: project-id,
            milestone-description: description,
            target-tons: target-tons,
            payment-amount: payment-amount,
            deadline: deadline,
            achievement-time: u0,
            verification-time: u0,
            status: MILESTONE-PENDING
        })
        
        (add-milestone-to-project project-id milestone-id)
        (var-set next-milestone-id (+ milestone-id u1))
        (ok milestone-id)
    )
)

;; Mark milestone as achieved
(define-public (achieve-milestone
    (milestone-id uint)
    (achievement-time uint)
)
    (let (
        (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
        (project (unwrap! (map-get? projects (get project-id milestone)) err-not-found))
    )
        (asserts! (is-eq tx-sender (get project-owner project)) err-unauthorized)
        (asserts! (is-eq (get status milestone) MILESTONE-PENDING) err-invalid-status)
        (asserts! (>= (get total-offset-verified project) (get target-tons milestone)) 
            err-milestone-not-ready)
        
        (map-set milestones milestone-id (merge milestone {
            status: MILESTONE-ACHIEVED,
            achievement-time: achievement-time
        }))
        
        (ok true)
    )
)

;; Verify and pay milestone
(define-public (verify-milestone
    (milestone-id uint)
    (verification-time uint)
)
    (let (
        (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
        (project (unwrap! (map-get? projects (get project-id milestone)) err-not-found))
        (verifier-info (unwrap! (map-get? verifiers tx-sender) err-not-verifier))
    )
        (asserts! (get authorized verifier-info) err-not-verifier)
        (asserts! (is-eq (get status milestone) MILESTONE-ACHIEVED) err-invalid-status)
        (asserts! (>= (var-get contract-balance) (get payment-amount milestone)) 
            err-insufficient-funds)
        
        ;; Transfer milestone payment
        (try! (as-contract (stx-transfer? 
            (get payment-amount milestone) 
            tx-sender 
            (get project-owner project))))
        (var-set contract-balance (- (var-get contract-balance) (get payment-amount milestone)))
        
        ;; Update milestone status
        (map-set milestones milestone-id (merge milestone {
            status: MILESTONE-PAID,
            verification-time: verification-time
        }))
        
        (ok true)
    )
)

;; Add or update verifier
(define-public (authorize-verifier
    (verifier-address principal)
    (specialization (string-ascii 50))
    (authorization-time uint)
)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set verifiers verifier-address {
            authorized: true,
            verification-count: u0,
            authorization-time: authorization-time,
            specialization: specialization
        })
        
        (ok true)
    )
)

;; Revoke verifier authorization
(define-public (revoke-verifier (verifier-address principal))
    (let (
        (verifier-info (unwrap! (map-get? verifiers verifier-address) err-not-found))
    )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set verifiers verifier-address (merge verifier-info {
            authorized: false
        }))
        
        (ok true)
    )
)

;; Update price per ton
(define-public (set-price-per-ton (new-price uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> new-price u0) err-invalid-amount)
        (var-set price-per-ton new-price)
        (ok true)
    )
)

;; Fund contract
(define-public (fund-contract (amount uint))
    (begin
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set contract-balance (+ (var-get contract-balance) amount))
        (ok true)
    )
)

;; Suspend project
(define-public (suspend-project (project-id uint))
    (let (
        (project (unwrap! (map-get? projects project-id) err-not-found))
    )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set projects project-id (merge project {
            status: PROJECT-SUSPENDED
        }))
        
        (ok true)
    )
)

;; Complete project
(define-public (complete-project (project-id uint))
    (let (
        (project (unwrap! (map-get? projects project-id) err-not-found))
    )
        (asserts! (is-eq tx-sender (get project-owner project)) err-unauthorized)
        
        (map-set projects project-id (merge project {
            status: PROJECT-COMPLETED
        }))
        
        (ok true)
    )
)

;; Withdraw excess funds (owner only)
(define-public (withdraw-funds (amount uint) (recipient principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= amount (var-get contract-balance)) err-insufficient-funds)
        
        (try! (as-contract (stx-transfer? amount tx-sender recipient)))
        (var-set contract-balance (- (var-get contract-balance) amount))
        (ok true)
    )
)