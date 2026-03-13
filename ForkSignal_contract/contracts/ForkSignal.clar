;; title: ForkSignal
;; version: 1.0.0
;; summary: Upgrade-proposal consensus, hard-fork coordination, and network-change ratification
;; description: ForkSignal allows stakeholders to create upgrade proposals, signal support
;;   for hard forks, and ratify network changes through on-chain voting with quorum thresholds.

;; ----- constants -----

;; Contract deployer is the governance admin
(define-constant CONTRACT_OWNER tx-sender)

;; Proposal status codes
(define-constant STATUS_DRAFT u0)
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_RATIFIED u2)
(define-constant STATUS_REJECTED u3)
(define-constant STATUS_CANCELLED u4)

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_NOT_FOUND (err u1001))
(define-constant ERR_ALREADY_VOTED (err u1002))
(define-constant ERR_PROPOSAL_NOT_ACTIVE (err u1003))
(define-constant ERR_VOTING_ENDED (err u1004))
(define-constant ERR_VOTING_NOT_ENDED (err u1005))
(define-constant ERR_ALREADY_FINALIZED (err u1006))
(define-constant ERR_INVALID_PARAMS (err u1007))
(define-constant ERR_COOLDOWN_ACTIVE (err u1008))

;; Governance parameters
(define-constant MIN_VOTING_PERIOD u144)        ;; ~1 day in blocks
(define-constant MAX_VOTING_PERIOD u20160)      ;; ~140 days in blocks
(define-constant QUORUM_THRESHOLD u500)         ;; 50.0% (basis points, out of 1000)
(define-constant APPROVAL_THRESHOLD u660)       ;; 66.0% super-majority required
(define-constant FORK_COOLDOWN_PERIOD u4320)    ;; ~30 days between ratified forks

;; ----- data vars -----

(define-data-var proposal-counter uint u0)
(define-data-var total-registered-voters uint u0)
(define-data-var last-ratified-block uint u0)

;; ----- data maps -----

;; Core proposal storage
(define-map proposals uint {
    title: (string-ascii 80),
    description: (string-ascii 256),
    proposal-type: (string-ascii 20),           ;; "upgrade", "hard-fork", "parameter"
    proposer: principal,
    start-block: uint,
    end-block: uint,
    status: uint,
    votes-for: uint,
    votes-against: uint,
    total-voters: uint,
    target-block: uint                           ;; proposed activation block height
})

;; Track individual votes per proposal
(define-map votes { proposal-id: uint, voter: principal } {
    support: bool,
    weight: uint
})

;; Registered voters (stakeholders eligible to signal)
(define-map registered-voters principal {
    weight: uint,
    registered-at: uint
})

;; ----- private functions -----

;; Check if a principal is a registered voter
(define-private (is-registered-voter (who principal))
    (is-some (map-get? registered-voters who))
)

;; Check if a proposal exists
(define-private (is-valid-proposal (proposal-id uint))
    (is-some (map-get? proposals proposal-id))
)

;; Get voter weight, defaulting to u0
(define-private (get-voter-weight (who principal))
    (default-to u0
        (get weight (map-get? registered-voters who))
    )
)

;; ----- public functions -----

;; Register a new voter / stakeholder with a given signaling weight
(define-public (register-voter (voter principal) (weight uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (> weight u0) ERR_INVALID_PARAMS)
        (let ((already-registered (is-registered-voter voter)))
            ;; Only bump counter for new registrations
            (if (not already-registered)
                (var-set total-registered-voters (+ (var-get total-registered-voters) u1))
                true
            )
            (map-set registered-voters voter {
                weight: weight,
                registered-at: stacks-block-height
            })
            (ok true)
        )
    )
)

;; Remove a voter
(define-public (remove-voter (voter principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-registered-voter voter) ERR_NOT_FOUND)
        (map-delete registered-voters voter)
        (var-set total-registered-voters (- (var-get total-registered-voters) u1))
        (ok true)
    )
)

;; Create a new upgrade / fork / parameter-change proposal
(define-public (create-proposal
    (title (string-ascii 80))
    (description (string-ascii 256))
    (proposal-type (string-ascii 20))
    (voting-duration uint)
    (target-block uint))
    (let (
        (proposal-id (+ (var-get proposal-counter) u1))
        (start stacks-block-height)
        (end (+ stacks-block-height voting-duration))
    )
        ;; Only registered voters may propose
        (asserts! (is-registered-voter tx-sender) ERR_UNAUTHORIZED)
        ;; Validate voting duration
        (asserts! (>= voting-duration MIN_VOTING_PERIOD) ERR_INVALID_PARAMS)
        (asserts! (<= voting-duration MAX_VOTING_PERIOD) ERR_INVALID_PARAMS)
        ;; Target block must be in the future
        (asserts! (> target-block end) ERR_INVALID_PARAMS)
        ;; Enforce cooldown after last ratified fork
        (asserts!
            (>= stacks-block-height (+ (var-get last-ratified-block) FORK_COOLDOWN_PERIOD))
            ERR_COOLDOWN_ACTIVE
        )

        (map-set proposals proposal-id {
            title: title,
            description: description,
            proposal-type: proposal-type,
            proposer: tx-sender,
            start-block: start,
            end-block: end,
            status: STATUS_ACTIVE,
            votes-for: u0,
            votes-against: u0,
            total-voters: u0,
            target-block: target-block
        })
        (var-set proposal-counter proposal-id)
        (ok proposal-id)
    )
)

;; Cast a vote (signal support or opposition) on an active proposal
(define-public (vote (proposal-id uint) (support bool))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
        (voter-weight (get-voter-weight tx-sender))
    )
        ;; Must be a registered voter
        (asserts! (is-registered-voter tx-sender) ERR_UNAUTHORIZED)
        ;; Proposal must be active
        (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_PROPOSAL_NOT_ACTIVE)
        ;; Voting window must still be open
        (asserts! (<= stacks-block-height (get end-block proposal)) ERR_VOTING_ENDED)
        ;; Must not have already voted
        (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)

        ;; Record vote
        (map-set votes { proposal-id: proposal-id, voter: tx-sender } {
            support: support,
            weight: voter-weight
        })

        ;; Update tallies
        (map-set proposals proposal-id
            (merge proposal {
                votes-for: (if support
                    (+ (get votes-for proposal) voter-weight)
                    (get votes-for proposal)),
                votes-against: (if (not support)
                    (+ (get votes-against proposal) voter-weight)
                    (get votes-against proposal)),
                total-voters: (+ (get total-voters proposal) u1)
            })
        )
        (ok true)
    )
)

;; Finalize a proposal once the voting period has concluded
(define-public (finalize-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
        (total-weight (+ (get votes-for proposal) (get votes-against proposal)))
        (registered (var-get total-registered-voters))
        ;; Quorum: did enough of the registered voters participate?
        (quorum-met (>= (* (get total-voters proposal) u1000) (* registered QUORUM_THRESHOLD)))
        ;; Approval: super-majority of weight in favour?
        (approved (if (> total-weight u0)
            (>= (* (get votes-for proposal) u1000) (* total-weight APPROVAL_THRESHOLD))
            false))
        (new-status (if (and quorum-met approved) STATUS_RATIFIED STATUS_REJECTED))
    )
        ;; Proposal must still be active
        (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_ALREADY_FINALIZED)
        ;; Voting window must have ended
        (asserts! (> stacks-block-height (get end-block proposal)) ERR_VOTING_NOT_ENDED)

        ;; If ratified, record the block for cooldown enforcement
        (if (is-eq new-status STATUS_RATIFIED)
            (var-set last-ratified-block stacks-block-height)
            true
        )

        (map-set proposals proposal-id
            (merge proposal { status: new-status })
        )
        (ok new-status)
    )
)

;; Allow the proposer (or admin) to cancel a proposal before voting ends
(define-public (cancel-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
    )
        (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_ALREADY_FINALIZED)
        (asserts!
            (or (is-eq tx-sender (get proposer proposal)) (is-eq tx-sender CONTRACT_OWNER))
            ERR_UNAUTHORIZED
        )
        (map-set proposals proposal-id
            (merge proposal { status: STATUS_CANCELLED })
        )
        (ok true)
    )
)

;; ----- read-only functions -----

;; Fetch full proposal details
(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

;; Get a voter's ballot on a specific proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
    (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Current proposal count
(define-read-only (get-proposal-count)
    (var-get proposal-counter)
)

;; Voter registration info
(define-read-only (get-voter-info (voter principal))
    (map-get? registered-voters voter)
)

;; Total registered voters
(define-read-only (get-total-voters)
    (var-get total-registered-voters)
)

;; Check if a proposal has been ratified
(define-read-only (is-ratified (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (is-eq (get status proposal) STATUS_RATIFIED)
        false
    )
)

;; Get the last block at which a fork was ratified (for cooldown checks)
(define-read-only (get-last-ratified-block)
    (var-get last-ratified-block)
)

;; Check whether a voter has already voted on a proposal
(define-read-only (has-voted (proposal-id uint) (voter principal))
    (is-some (map-get? votes { proposal-id: proposal-id, voter: voter }))
)
