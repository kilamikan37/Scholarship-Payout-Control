(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-deadline-passed (err u107))
(define-constant err-too-early (err u108))
(define-constant err-milestone-not-found (err u109))
(define-constant err-milestone-already-completed (err u110))
(define-constant err-milestone-not-completed (err u111))
(define-constant err-invalid-milestone-order (err u112))

(define-data-var next-scholarship-id uint u1)
(define-data-var next-application-id uint u1)
(define-data-var contract-balance uint u0)
(define-data-var current-block uint u0)
(define-data-var next-milestone-id uint u1)

(define-map scholarships
    { scholarship-id: uint }
    {
        name: (string-ascii 100),
        description: (string-ascii 500),
        amount: uint,
        deadline: uint,
        max-recipients: uint,
        current-recipients: uint,
        admin: principal,
        active: bool,
    }
)

(define-map applications
    { application-id: uint }
    {
        scholarship-id: uint,
        applicant: principal,
        amount-requested: uint,
        status: (string-ascii 20),
        submitted-at: uint,
        reviewed-at: (optional uint),
        reviewer: (optional principal),
        justification: (string-ascii 1000),
    }
)

(define-map disbursements
    { disbursement-id: uint }
    {
        application-id: uint,
        recipient: principal,
        amount: uint,
        disbursed-at: uint,
        transaction-hash: (buff 32),
    }
)

(define-map scholarship-admins
    {
        scholarship-id: uint,
        admin: principal,
    }
    { authorized: bool }
)

(define-map user-applications
    {
        user: principal,
        scholarship-id: uint,
    }
    { application-id: uint }
)

(define-map milestones
    { milestone-id: uint }
    {
        scholarship-id: uint,
        order: uint,
        name: (string-ascii 100),
        description: (string-ascii 500),
        percentage: uint,
        due-date: (optional uint),
        active: bool,
    }
)

(define-map milestone-progress
    {
        application-id: uint,
        milestone-id: uint,
    }
    {
        completed: bool,
        completed-at: (optional uint),
        verified-by: (optional principal),
        evidence-hash: (optional (buff 32)),
    }
)

(define-map milestone-payments
    { payment-id: uint }
    {
        application-id: uint,
        milestone-id: uint,
        amount: uint,
        paid-at: uint,
        recipient: principal,
    }
)

(define-public (update-block-height (new-height uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set current-block new-height)
        (ok new-height)
    )
)

(define-public (create-scholarship
        (name (string-ascii 100))
        (description (string-ascii 500))
        (amount uint)
        (deadline uint)
        (max-recipients uint)
    )
    (let ((scholarship-id (var-get next-scholarship-id)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (> deadline (var-get current-block)) err-deadline-passed)
        (asserts! (> max-recipients u0) err-invalid-amount)

        (map-set scholarships { scholarship-id: scholarship-id } {
            name: name,
            description: description,
            amount: amount,
            deadline: deadline,
            max-recipients: max-recipients,
            current-recipients: u0,
            admin: tx-sender,
            active: true,
        })

        (map-set scholarship-admins {
            scholarship-id: scholarship-id,
            admin: tx-sender,
        } { authorized: true }
        )

        (var-set next-scholarship-id (+ scholarship-id u1))
        (ok scholarship-id)
    )
)

(define-public (add-scholarship-admin
        (scholarship-id uint)
        (admin principal)
    )
    (let ((scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
            err-not-found
        )))
        (asserts! (is-eq tx-sender (get admin scholarship)) err-unauthorized)

        (map-set scholarship-admins {
            scholarship-id: scholarship-id,
            admin: admin,
        } { authorized: true }
        )
        (ok true)
    )
)

(define-public (remove-scholarship-admin
        (scholarship-id uint)
        (admin principal)
    )
    (let ((scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
            err-not-found
        )))
        (asserts! (is-eq tx-sender (get admin scholarship)) err-unauthorized)
        (asserts! (not (is-eq admin tx-sender)) err-unauthorized)

        (map-delete scholarship-admins {
            scholarship-id: scholarship-id,
            admin: admin,
        })
        (ok true)
    )
)

(define-public (apply-for-scholarship
        (scholarship-id uint)
        (amount-requested uint)
        (justification (string-ascii 1000))
    )
    (let (
            (scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
                err-not-found
            ))
            (application-id (var-get next-application-id))
            (current-block-value (var-get current-block))
        )
        (asserts! (get active scholarship) err-invalid-status)
        (asserts! (< current-block-value (get deadline scholarship))
            err-deadline-passed
        )
        (asserts! (> amount-requested u0) err-invalid-amount)
        (asserts! (<= amount-requested (get amount scholarship))
            err-invalid-amount
        )
        (asserts!
            (is-none (map-get? user-applications {
                user: tx-sender,
                scholarship-id: scholarship-id,
            }))
            err-already-exists
        )

        (map-set applications { application-id: application-id } {
            scholarship-id: scholarship-id,
            applicant: tx-sender,
            amount-requested: amount-requested,
            status: "pending",
            submitted-at: current-block-value,
            reviewed-at: none,
            reviewer: none,
            justification: justification,
        })

        (map-set user-applications {
            user: tx-sender,
            scholarship-id: scholarship-id,
        } { application-id: application-id }
        )

        (var-set next-application-id (+ application-id u1))
        (ok application-id)
    )
)

(define-public (review-application
        (application-id uint)
        (status (string-ascii 20))
    )
    (let (
            (application (unwrap! (map-get? applications { application-id: application-id })
                err-not-found
            ))
            (scholarship-id (get scholarship-id application))
            (scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
                err-not-found
            ))
            (is-admin (is-scholarship-admin scholarship-id tx-sender))
        )
        (asserts! is-admin err-unauthorized)
        (asserts! (is-eq (get status application) "pending") err-invalid-status)
        (asserts! (or (is-eq status "approved") (is-eq status "rejected"))
            err-invalid-status
        )

        (map-set applications { application-id: application-id }
            (merge application {
                status: status,
                reviewed-at: (some (var-get current-block)),
                reviewer: (some tx-sender),
            })
        )

        (if (is-eq status "approved")
            (map-set scholarships { scholarship-id: scholarship-id }
                (merge scholarship { current-recipients: (+ (get current-recipients scholarship) u1) })
            )
            true
        )

        (ok true)
    )
)

(define-public (fund-contract)
    (let ((amount (stx-get-balance tx-sender)))
        (asserts! (> amount u0) err-invalid-amount)
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set contract-balance (+ (var-get contract-balance) amount))
        (ok amount)
    )
)

(define-public (withdraw-funds (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (>= (var-get contract-balance) amount) err-insufficient-funds)
        (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
        (var-set contract-balance (- (var-get contract-balance) amount))
        (ok amount)
    )
)

(define-public (disburse-scholarship (application-id uint))
    (let (
            (application (unwrap! (map-get? applications { application-id: application-id })
                err-not-found
            ))
            (scholarship-id (get scholarship-id application))
            (scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
                err-not-found
            ))
            (is-admin (is-scholarship-admin scholarship-id tx-sender))
            (amount (get amount-requested application))
            (recipient (get applicant application))
        )
        (asserts! is-admin err-unauthorized)
        (asserts! (is-eq (get status application) "approved") err-invalid-status)
        (asserts! (>= (var-get contract-balance) amount) err-insufficient-funds)

        (try! (as-contract (stx-transfer? amount tx-sender recipient)))
        (var-set contract-balance (- (var-get contract-balance) amount))

        (map-set applications { application-id: application-id }
            (merge application { status: "disbursed" })
        )

        (map-set disbursements { disbursement-id: application-id } {
            application-id: application-id,
            recipient: recipient,
            amount: amount,
            disbursed-at: (var-get current-block),
            transaction-hash: 0x00,
        })

        (ok amount)
    )
)

(define-public (update-scholarship
        (scholarship-id uint)
        (name (string-ascii 100))
        (description (string-ascii 500))
        (amount uint)
        (deadline uint)
        (max-recipients uint)
    )
    (let ((scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
            err-not-found
        )))
        (asserts! (is-eq tx-sender (get admin scholarship)) err-unauthorized)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (> max-recipients u0) err-invalid-amount)

        (map-set scholarships { scholarship-id: scholarship-id }
            (merge scholarship {
                name: name,
                description: description,
                amount: amount,
                deadline: deadline,
                max-recipients: max-recipients,
            })
        )
        (ok true)
    )
)

(define-public (deactivate-scholarship (scholarship-id uint))
    (let ((scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
            err-not-found
        )))
        (asserts! (is-eq tx-sender (get admin scholarship)) err-unauthorized)

        (map-set scholarships { scholarship-id: scholarship-id }
            (merge scholarship { active: false })
        )
        (ok true)
    )
)

(define-public (reactivate-scholarship (scholarship-id uint))
    (let ((scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
            err-not-found
        )))
        (asserts! (is-eq tx-sender (get admin scholarship)) err-unauthorized)

        (map-set scholarships { scholarship-id: scholarship-id }
            (merge scholarship { active: true })
        )
        (ok true)
    )
)

(define-public (batch-approve-applications (application-ids (list 20 uint)))
    (begin
        (map batch-review-helper application-ids)
        (ok (len application-ids))
    )
)

(define-private (batch-review-helper (application-id uint))
    (let (
            (application (unwrap-panic (map-get? applications { application-id: application-id })))
            (scholarship-id (get scholarship-id application))
        )
        (if (is-scholarship-admin scholarship-id tx-sender)
            (map-set applications { application-id: application-id }
                (merge application {
                    status: "approved",
                    reviewed-at: (some (var-get current-block)),
                    reviewer: (some tx-sender),
                })
            )
            false
        )
    )
)

(define-public (bulk-disburse (application-ids (list 10 uint)))
    (begin
        (fold bulk-disburse-helper application-ids (ok u0))
    )
)

(define-private (bulk-disburse-helper
        (application-id uint)
        (previous-result (response uint uint))
    )
    (let (
            (application (unwrap! (map-get? applications { application-id: application-id })
                previous-result
            ))
            (scholarship-id (get scholarship-id application))
            (amount (get amount-requested application))
            (recipient (get applicant application))
        )
        (if (and
                (is-ok previous-result)
                (is-scholarship-admin scholarship-id tx-sender)
                (is-eq (get status application) "approved")
                (>= (var-get contract-balance) amount)
            )
            (begin
                (try! (as-contract (stx-transfer? amount tx-sender recipient)))
                (var-set contract-balance (- (var-get contract-balance) amount))

                (map-set applications { application-id: application-id }
                    (merge application { status: "disbursed" })
                )

                (map-set disbursements { disbursement-id: application-id } {
                    application-id: application-id,
                    recipient: recipient,
                    amount: amount,
                    disbursed-at: (var-get current-block),
                    transaction-hash: 0x00,
                })
                (ok (+ (unwrap-panic previous-result) amount))
            )
            previous-result
        )
    )
)

(define-public (emergency-pause-scholarship (scholarship-id uint))
    (let ((scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
            err-not-found
        )))
        (asserts!
            (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get admin scholarship)))
            err-unauthorized
        )

        (map-set scholarships { scholarship-id: scholarship-id }
            (merge scholarship { active: false })
        )
        (ok true)
    )
)

(define-public (extend-scholarship-deadline
        (scholarship-id uint)
        (new-deadline uint)
    )
    (let ((scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
            err-not-found
        )))
        (asserts! (is-eq tx-sender (get admin scholarship)) err-unauthorized)
        (asserts! (> new-deadline (var-get current-block)) err-deadline-passed)

        (map-set scholarships { scholarship-id: scholarship-id }
            (merge scholarship { deadline: new-deadline })
        )
        (ok true)
    )
)

(define-read-only (get-scholarship (scholarship-id uint))
    (map-get? scholarships { scholarship-id: scholarship-id })
)

(define-read-only (get-application (application-id uint))
    (map-get? applications { application-id: application-id })
)

(define-read-only (get-disbursement (disbursement-id uint))
    (map-get? disbursements { disbursement-id: disbursement-id })
)

(define-read-only (get-user-application
        (user principal)
        (scholarship-id uint)
    )
    (map-get? user-applications {
        user: user,
        scholarship-id: scholarship-id,
    })
)

(define-read-only (is-scholarship-admin
        (scholarship-id uint)
        (user principal)
    )
    (default-to false
        (get authorized
            (map-get? scholarship-admins {
                scholarship-id: scholarship-id,
                admin: user,
            })
        ))
)

(define-read-only (get-contract-balance)
    (var-get contract-balance)
)

(define-read-only (get-total-scholarships)
    (- (var-get next-scholarship-id) u1)
)

(define-read-only (get-total-applications)
    (- (var-get next-application-id) u1)
)

(define-read-only (get-application-status (application-id uint))
    (match (map-get? applications { application-id: application-id })
        application (ok (get status application))
        err-not-found
    )
)

(define-read-only (get-scholarship-stats (scholarship-id uint))
    (match (map-get? scholarships { scholarship-id: scholarship-id })
        scholarship (ok {
            current-recipients: (get current-recipients scholarship),
            max-recipients: (get max-recipients scholarship),
            deadline: (get deadline scholarship),
            active: (get active scholarship),
            blocks-remaining: (if (> (get deadline scholarship) (var-get current-block))
                (- (get deadline scholarship) (var-get current-block))
                u0
            ),
        })
        err-not-found
    )
)

(define-read-only (check-scholarship-eligibility
        (scholarship-id uint)
        (user principal)
    )
    (let (
            (scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
                err-not-found
            ))
            (existing-application (map-get? user-applications {
                user: user,
                scholarship-id: scholarship-id,
            }))
        )
        (ok {
            eligible: (and
                (get active scholarship)
                (< (var-get current-block) (get deadline scholarship))
                (< (get current-recipients scholarship)
                    (get max-recipients scholarship)
                )
                (is-none existing-application)
            ),
            reason: (if (not (get active scholarship))
                "scholarship-inactive"
                (if (>= (var-get current-block) (get deadline scholarship))
                    "deadline-passed"
                    (if (>= (get current-recipients scholarship)
                            (get max-recipients scholarship)
                        )
                        "max-recipients-reached"
                        (if (is-some existing-application)
                            "already-applied"
                            "eligible"
                        )
                    )
                )
            ),
        })
    )
)

(define-read-only (get-pending-applications (scholarship-id uint))
    (let ((max-applications u50))
        (filter-applications scholarship-id "pending" max-applications)
    )
)

(define-read-only (get-approved-applications (scholarship-id uint))
    (let ((max-applications u50))
        (filter-applications scholarship-id "approved" max-applications)
    )
)

(define-private (filter-applications
        (scholarship-id uint)
        (target-status (string-ascii 20))
        (max-count uint)
    )
    (fold check-application-status
        (list
            u1             u2             u3             u4             u5
            u6             u7             u8             u9             u10
            u11             u12             u13             u14             u15
            u16             u17             u18             u19
            u20             u21             u22             u23             u24
            u25             u26             u27             u28             u29
            u30             u31             u32             u33             u34
            u35             u36
            u37             u38             u39             u40             u41
            u42             u43             u44             u45             u46
            u47             u48             u49             u50
        ) {
        target-scholarship: scholarship-id,
        target-status: target-status,
        results: (list),
        count: u0,
        max-count: max-count,
    })
)

(define-private (check-application-status
        (app-id uint)
        (state {
            target-scholarship: uint,
            target-status: (string-ascii 20),
            results: (list 50 uint),
            count: uint,
            max-count: uint,
        })
    )
    (if (< (get count state) (get max-count state))
        (match (map-get? applications { application-id: app-id })
            application (if (and
                    (is-eq (get scholarship-id application)
                        (get target-scholarship state)
                    )
                    (is-eq (get status application) (get target-status state))
                )
                {
                    target-scholarship: (get target-scholarship state),
                    target-status: (get target-status state),
                    results: (unwrap-panic (as-max-len? (append (get results state) app-id) u50)),
                    count: (+ (get count state) u1),
                    max-count: (get max-count state),
                }
                state
            )
            state
        )
        state
    )
)

(define-read-only (get-scholarship-applications (scholarship-id uint))
    (get results (filter-applications scholarship-id "pending" u50))
)

(define-read-only (calculate-scholarship-utilization (scholarship-id uint))
    (match (map-get? scholarships { scholarship-id: scholarship-id })
        scholarship (ok {
            utilization-percentage: (if (> (get max-recipients scholarship) u0)
                (/ (* (get current-recipients scholarship) u100)
                    (get max-recipients scholarship)
                )
                u0
            ),
            remaining-slots: (- (get max-recipients scholarship)
                (get current-recipients scholarship)
            ),
            deadline-status: (if (< (var-get current-block) (get deadline scholarship))
                "active"
                "expired"
            ),
        })
        err-not-found
    )
)

(define-read-only (get-contract-stats)
    (ok {
        total-scholarships: (get-total-scholarships),
        total-applications: (get-total-applications),
        contract-balance: (var-get contract-balance),
        current-block: (var-get current-block),
    })
)

(define-read-only (get-all-scholarships)
    (let ((total (get-total-scholarships)))
        (fold get-scholarship-info
            (list
                u1                 u2                 u3                 u4
                u5                 u6                 u7                 u8
                u9                 u10                 u11                 u12
                u13                 u14                 u15                 u16
                u17                 u18
                u19                 u20
            )
            (list)
        )
    )
)

(define-private (get-scholarship-info
        (scholarship-id uint)
        (results (list
            20
            (optional {
                scholarship-id: uint,
                name: (string-ascii 100),
                amount: uint,
                deadline: uint,
                active: bool,
            })
        ))
    )
    (let ((scholarship (map-get? scholarships { scholarship-id: scholarship-id })))
        (match scholarship
            s (unwrap-panic (as-max-len?
                (append results
                    (some {
                        scholarship-id: scholarship-id,
                        name: (get name s),
                        amount: (get amount s),
                        deadline: (get deadline s),
                        active: (get active s),
                    })
                )
                u20
            ))
            results
        )
    )
)

(define-read-only (get-application-history (user principal))
    (let ((total-apps (get-total-applications)))
        (fold find-user-applications
            (list
                u1                 u2                 u3                 u4
                u5                 u6                 u7                 u8
                u9                 u10                 u11                 u12
                u13                 u14                 u15                 u16
                u17                 u18
                u19                 u20
            ) {
            user: user,
            results: (list),
        })
    )
)

(define-private (find-user-applications
        (app-id uint)
        (state {
            user: principal,
            results: (list 20 uint),
        })
    )
    (let ((application (map-get? applications { application-id: app-id })))
        (match application
            app (if (is-eq (get applicant app) (get user state))
                {
                    user: (get user state),
                    results: (unwrap-panic (as-max-len? (append (get results state) app-id) u20)),
                }
                state
            )
            state
        )
    )
)

(define-public (cancel-application (application-id uint))
    (let ((application (unwrap! (map-get? applications { application-id: application-id })
            err-not-found
        )))
        (asserts! (is-eq tx-sender (get applicant application)) err-unauthorized)
        (asserts! (is-eq (get status application) "pending") err-invalid-status)

        (map-set applications { application-id: application-id }
            (merge application { status: "cancelled" })
        )
        (ok true)
    )
)

(define-public (transfer-scholarship-ownership
        (scholarship-id uint)
        (new-admin principal)
    )
    (let ((scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
            err-not-found
        )))
        (asserts! (is-eq tx-sender (get admin scholarship)) err-unauthorized)

        (map-set scholarships { scholarship-id: scholarship-id }
            (merge scholarship { admin: new-admin })
        )

        (map-set scholarship-admins {
            scholarship-id: scholarship-id,
            admin: new-admin,
        } { authorized: true }
        )
        (ok true)
    )
)

(define-public (create-milestone
        (scholarship-id uint)
        (order uint)
        (name (string-ascii 100))
        (description (string-ascii 500))
        (percentage uint)
        (due-date (optional uint))
    )
    (let ((milestone-id (var-get next-milestone-id)))
        (asserts! (is-scholarship-admin scholarship-id tx-sender)
            err-unauthorized
        )
        (asserts! (> percentage u0) err-invalid-amount)
        (asserts! (<= percentage u100) err-invalid-amount)
        (asserts! (is-none (get-milestone-by-order scholarship-id order))
            err-already-exists
        )

        (map-set milestones { milestone-id: milestone-id } {
            scholarship-id: scholarship-id,
            order: order,
            name: name,
            description: description,
            percentage: percentage,
            due-date: due-date,
            active: true,
        })

        (var-set next-milestone-id (+ milestone-id u1))
        (ok milestone-id)
    )
)

(define-public (update-milestone
        (milestone-id uint)
        (name (string-ascii 100))
        (description (string-ascii 500))
        (percentage uint)
        (due-date (optional uint))
    )
    (let (
            (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id })
                err-milestone-not-found
            ))
            (scholarship-id (get scholarship-id milestone))
        )
        (asserts! (is-scholarship-admin scholarship-id tx-sender)
            err-unauthorized
        )
        (asserts! (> percentage u0) err-invalid-amount)
        (asserts! (<= percentage u100) err-invalid-amount)

        (map-set milestones { milestone-id: milestone-id }
            (merge milestone {
                name: name,
                description: description,
                percentage: percentage,
                due-date: due-date,
            })
        )
        (ok true)
    )
)

(define-public (submit-milestone-completion
        (application-id uint)
        (milestone-id uint)
        (evidence-hash (buff 32))
    )
    (let (
            (application (unwrap! (map-get? applications { application-id: application-id })
                err-not-found
            ))
            (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id })
                err-milestone-not-found
            ))
            (existing-progress (map-get? milestone-progress {
                application-id: application-id,
                milestone-id: milestone-id,
            }))
        )
        (asserts! (is-eq tx-sender (get applicant application)) err-unauthorized)
        (asserts!
            (is-eq (get scholarship-id milestone)
                (get scholarship-id application)
            )
            err-milestone-not-found
        )
        (asserts! (get active milestone) err-invalid-status)
        (asserts!
            (or
                (is-none existing-progress)
                (not (get completed (unwrap-panic existing-progress)))
            )
            err-milestone-already-completed
        )

        (map-set milestone-progress {
            application-id: application-id,
            milestone-id: milestone-id,
        } {
            completed: false,
            completed-at: none,
            verified-by: none,
            evidence-hash: (some evidence-hash),
        })
        (ok true)
    )
)

(define-public (verify-milestone-completion
        (application-id uint)
        (milestone-id uint)
        (approve bool)
    )
    (let (
            (application (unwrap! (map-get? applications { application-id: application-id })
                err-not-found
            ))
            (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id })
                err-milestone-not-found
            ))
            (progress (unwrap!
                (map-get? milestone-progress {
                    application-id: application-id,
                    milestone-id: milestone-id,
                })
                err-milestone-not-found
            ))
        )
        (asserts!
            (is-scholarship-admin (get scholarship-id application) tx-sender)
            err-unauthorized
        )
        (asserts! (not (get completed progress)) err-milestone-already-completed)
        (asserts! (is-some (get evidence-hash progress)) err-milestone-not-found)

        (if approve
            (map-set milestone-progress {
                application-id: application-id,
                milestone-id: milestone-id,
            }
                (merge progress {
                    completed: true,
                    completed-at: (some (var-get current-block)),
                    verified-by: (some tx-sender),
                })
            )
            (map-delete milestone-progress {
                application-id: application-id,
                milestone-id: milestone-id,
            })
        )
        (ok approve)
    )
)

(define-public (disburse-milestone-payment
        (application-id uint)
        (milestone-id uint)
    )
    (let (
            (application (unwrap! (map-get? applications { application-id: application-id })
                err-not-found
            ))
            (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id })
                err-milestone-not-found
            ))
            (progress (unwrap!
                (map-get? milestone-progress {
                    application-id: application-id,
                    milestone-id: milestone-id,
                })
                err-milestone-not-found
            ))
            (scholarship-id (get scholarship-id application))
            (scholarship (unwrap! (map-get? scholarships { scholarship-id: scholarship-id })
                err-not-found
            ))
            (amount-requested (get amount-requested application))
            (milestone-amount (/ (* amount-requested (get percentage milestone)) u100))
            (recipient (get applicant application))
        )
        (asserts! (is-scholarship-admin scholarship-id tx-sender)
            err-unauthorized
        )
        (asserts! (is-eq (get status application) "approved") err-invalid-status)
        (asserts! (get completed progress) err-milestone-not-completed)
        (asserts! (get active milestone) err-invalid-status)
        (asserts! (>= (var-get contract-balance) milestone-amount)
            err-insufficient-funds
        )
        (asserts! (is-none (get-milestone-payment application-id milestone-id))
            err-already-exists
        )
        (asserts! (validate-milestone-order application-id milestone-id)
            err-invalid-milestone-order
        )

        (try! (as-contract (stx-transfer? milestone-amount tx-sender recipient)))
        (var-set contract-balance (- (var-get contract-balance) milestone-amount))

        (map-set milestone-payments { payment-id: milestone-id } {
            application-id: application-id,
            milestone-id: milestone-id,
            amount: milestone-amount,
            paid-at: (var-get current-block),
            recipient: recipient,
        })

        (ok milestone-amount)
    )
)

(define-read-only (get-milestone (milestone-id uint))
    (map-get? milestones { milestone-id: milestone-id })
)

(define-read-only (get-milestone-progress
        (application-id uint)
        (milestone-id uint)
    )
    (map-get? milestone-progress {
        application-id: application-id,
        milestone-id: milestone-id,
    })
)

(define-read-only (get-milestone-payment
        (application-id uint)
        (milestone-id uint)
    )
    (get result
        (fold find-milestone-payment (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) {
            target-application: application-id,
            target-milestone: milestone-id,
            result: none,
        })
    )
)

(define-private (find-milestone-payment
        (payment-id uint)
        (state {
            target-application: uint,
            target-milestone: uint,
            result: (optional {
                application-id: uint,
                milestone-id: uint,
                amount: uint,
                paid-at: uint,
                recipient: principal,
            }),
        })
    )
    (if (is-some (get result state))
        state
        (match (map-get? milestone-payments { payment-id: payment-id })
            payment (if (and
                    (is-eq (get application-id payment)
                        (get target-application state)
                    )
                    (is-eq (get milestone-id payment)
                        (get target-milestone state)
                    )
                )
                (merge state { result: (some payment) })
                state
            )
            state
        )
    )
)

(define-read-only (get-milestone-by-order
        (scholarship-id uint)
        (order uint)
    )
    (get result
        (fold find-milestone-by-order (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) {
            target-scholarship: scholarship-id,
            target-order: order,
            result: none,
        })
    )
)

(define-private (find-milestone-by-order
        (milestone-id uint)
        (state {
            target-scholarship: uint,
            target-order: uint,
            result: (optional {
                scholarship-id: uint,
                order: uint,
                name: (string-ascii 100),
                description: (string-ascii 500),
                percentage: uint,
                due-date: (optional uint),
                active: bool,
            }),
        })
    )
    (if (is-some (get result state))
        state
        (match (map-get? milestones { milestone-id: milestone-id })
            milestone (if (and
                    (is-eq (get scholarship-id milestone)
                        (get target-scholarship state)
                    )
                    (is-eq (get order milestone) (get target-order state))
                )
                (merge state { result: (some milestone) })
                state
            )
            state
        )
    )
)

(define-read-only (validate-milestone-order
        (application-id uint)
        (milestone-id uint)
    )
    (let (
            (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id }) false))
            (current-order (get order milestone))
        )
        (if (is-eq current-order u1)
            true
            (is-some (get-milestone-payment application-id (- milestone-id u1)))
        )
    )
)

(define-read-only (get-application-milestone-summary (application-id uint))
    (let (
            (application (unwrap! (map-get? applications { application-id: application-id })
                err-not-found
            ))
            (scholarship-id (get scholarship-id application))
        )
        (ok {
            total-milestones: (count-scholarship-milestones scholarship-id),
            completed-milestones: (count-completed-milestones application-id),
            total-paid: (calculate-total-paid application-id),
        })
    )
)

(define-private (count-scholarship-milestones (scholarship-id uint))
    (fold count-milestones-helper (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) {
        target-scholarship: scholarship-id,
        count: u0,
    })
)

(define-private (count-milestones-helper
        (milestone-id uint)
        (state {
            target-scholarship: uint,
            count: uint,
        })
    )
    (match (map-get? milestones { milestone-id: milestone-id })
        milestone (if (is-eq (get scholarship-id milestone) (get target-scholarship state))
            {
                target-scholarship: (get target-scholarship state),
                count: (+ (get count state) u1),
            }
            state
        )
        state
    )
)

(define-private (count-completed-milestones (application-id uint))
    (fold count-completed-helper (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) {
        target-application: application-id,
        count: u0,
    })
)

(define-private (count-completed-helper
        (milestone-id uint)
        (state {
            target-application: uint,
            count: uint,
        })
    )
    (match (map-get? milestone-progress {
        application-id: (get target-application state),
        milestone-id: milestone-id,
    })
        progress (if (get completed progress)
            {
                target-application: (get target-application state),
                count: (+ (get count state) u1),
            }
            state
        )
        state
    )
)

(define-private (calculate-total-paid (application-id uint))
    (get total
        (fold sum-payments-helper (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) {
            target-application: application-id,
            total: u0,
        })
    )
)

(define-private (sum-payments-helper
        (payment-id uint)
        (state {
            target-application: uint,
            total: uint,
        })
    )
    (match (map-get? milestone-payments { payment-id: payment-id })
        payment (if (is-eq (get application-id payment) (get target-application state))
            {
                target-application: (get target-application state),
                total: (+ (get total state) (get amount payment)),
            }
            state
        )
        state
    )
)

(define-read-only (get-actual-contract-balance)
    (stx-get-balance (as-contract tx-sender))
)

(define-public (sync-contract-balance)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (let ((actual (stx-get-balance (as-contract tx-sender))))
            (var-set contract-balance actual)
            (ok actual)
        )
    )
)
