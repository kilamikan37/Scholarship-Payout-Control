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

(define-data-var next-scholarship-id uint u1)
(define-data-var next-application-id uint u1)
(define-data-var contract-balance uint u0)
(define-data-var current-block uint u0)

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
        (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19
            u20 u21 u22 u23 u24 u25 u26 u27 u28 u29 u30 u31 u32 u33 u34 u35 u36
            u37 u38 u39 u40 u41 u42 u43 u44 u45 u46 u47 u48 u49 u50) {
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
            (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18
                u19 u20)
            (list)
        )
    )
)

(define-private (get-scholarship-info
        (scholarship-id uint)
        (results (list 20
            (optional {
            scholarship-id: uint,
            name: (string-ascii 100),
            amount: uint,
            deadline: uint,
            active: bool,
        })))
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
            (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18
                u19 u20) {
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
