;; AI Reputation Protocol (RepAI)
;; A decentralized reputation system for AI ecosystem participants
;; Tracks user activities, manages reputation scores with decay mechanism

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_USER_NOT_FOUND (err u101))
(define-constant ERR_USER_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_ACTIVITY (err u103))
(define-constant ERR_INVALID_SCORE (err u104))
(define-constant ERR_SYSTEM_PAUSED (err u105))
(define-constant ERR_INVALID_FEEDBACK (err u106))
(define-constant ERR_SELF_FEEDBACK (err u107))

;; Activity type constants
(define-constant ACTIVITY_TRAINING_COMPLETED u1)
(define-constant ACTIVITY_MODEL_SUBMITTED u2)
(define-constant ACTIVITY_DATA_CONTRIBUTED u3)
(define-constant ACTIVITY_PEER_REVIEW u4)
(define-constant ACTIVITY_COMMUNITY_HELP u5)
(define-constant ACTIVITY_VIOLATION_REPORTED u6)
(define-constant ACTIVITY_SPAM_DETECTED u7)
(define-constant ACTIVITY_HARMFUL_CONTENT u8)

;; Scoring weights
(define-constant WEIGHT_TRAINING_COMPLETED u25)
(define-constant WEIGHT_MODEL_SUBMITTED u50)
(define-constant WEIGHT_DATA_CONTRIBUTED u30)
(define-constant WEIGHT_PEER_REVIEW u20)
(define-constant WEIGHT_COMMUNITY_HELP u15)
(define-constant WEIGHT_VIOLATION_REPORTED -10)
(define-constant WEIGHT_SPAM_DETECTED -20)
(define-constant WEIGHT_HARMFUL_CONTENT -25)

;; System parameters
(define-constant MAX_REPUTATION u10000)
(define-constant MIN_REPUTATION u0)
(define-constant FEEDBACK_IMPACT u5)
(define-constant DAILY_DECAY_RATE u99) ;; 1% decay per day (99/100)
(define-constant BLOCKS_PER_DAY u144) ;; Approximate blocks per day on Stacks

;; Data Variables
(define-data-var contract-admin principal CONTRACT_OWNER)
(define-data-var system-paused bool false)
(define-data-var total-users uint u0)
(define-data-var activity-counter uint u0)

;; Data Maps
;; User profile information
(define-map user-profiles
    principal
    {
        username: (string-ascii 50),
        bio: (string-ascii 200),
        reputation-score: uint,
        last-activity-block: uint,
        total-activities: uint,
        positive-feedback: uint,
        negative-feedback: uint,
        registration-block: uint,
        is-active: bool
    }
)

;; Activity records
(define-map activity-records
    uint
    {
        user: principal,
        activity-type: uint,
        points-awarded: int,
        block-height: uint,
        description: (string-ascii 100)
    }
)

;; Feedback records
(define-map feedback-records
    {from-user: principal, to-user: principal, block-height: uint}
    {
        is-positive: bool,
        comment: (string-ascii 200)
    }
)

;; Activity type definitions
(define-map activity-weights
    uint
    int
)

;; User activity history tracking
(define-map user-activity-history
    {user: principal, activity-id: uint}
    {
        activity-type: uint,
        timestamp: uint,
        points: int
    }
)

;; Reputation milestones tracking
(define-map reputation-milestones
    principal
    {
        bronze-achieved: bool,
        silver-achieved: bool,
        gold-achieved: bool,
        platinum-achieved: bool
    }
)

;; Initialize activity weights
(map-set activity-weights ACTIVITY_TRAINING_COMPLETED (to-int WEIGHT_TRAINING_COMPLETED))
(map-set activity-weights ACTIVITY_MODEL_SUBMITTED (to-int WEIGHT_MODEL_SUBMITTED))
(map-set activity-weights ACTIVITY_DATA_CONTRIBUTED (to-int WEIGHT_DATA_CONTRIBUTED))
(map-set activity-weights ACTIVITY_PEER_REVIEW (to-int WEIGHT_PEER_REVIEW))
(map-set activity-weights ACTIVITY_COMMUNITY_HELP (to-int WEIGHT_COMMUNITY_HELP))
(map-set activity-weights ACTIVITY_VIOLATION_REPORTED WEIGHT_VIOLATION_REPORTED)
(map-set activity-weights ACTIVITY_SPAM_DETECTED WEIGHT_SPAM_DETECTED)
(map-set activity-weights ACTIVITY_HARMFUL_CONTENT WEIGHT_HARMFUL_CONTENT)

;; Public Functions

;; Register a new user
(define-public (register-user (username (string-ascii 50)) (bio (string-ascii 200)))
    (let (
        (caller tx-sender)
        (existing-user (map-get? user-profiles caller))
    )
        (asserts! (not (var-get system-paused)) ERR_SYSTEM_PAUSED)
        (asserts! (is-none existing-user) ERR_USER_ALREADY_EXISTS)
        
        (map-set user-profiles caller {
            username: username,
            bio: bio,
            reputation-score: u100, ;; Starting reputation
            last-activity-block: stacks-block-height,
            total-activities: u0,
            positive-feedback: u0,
            negative-feedback: u0,
            registration-block: stacks-block-height,
            is-active: true
        })
        
        ;; Initialize milestone tracking
        (map-set reputation-milestones caller {
            bronze-achieved: false,
            silver-achieved: false,
            gold-achieved: false,
            platinum-achieved: false
        })
        
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
    )
)

;; Submit an activity
(define-public (submit-activity (activity-type uint) (description (string-ascii 100)))
    (let (
        (caller tx-sender)
        (user-profile (unwrap! (map-get? user-profiles caller) ERR_USER_NOT_FOUND))
        (activity-weight (match (map-get? activity-weights activity-type) weight weight 0))
        (current-activity-id (var-get activity-counter))
        (current-reputation (get reputation-score user-profile))
        (decayed-reputation (calculate-decayed-reputation caller current-reputation (get last-activity-block user-profile)))
        (new-reputation (calculate-new-reputation decayed-reputation activity-weight))
    )
        (asserts! (not (var-get system-paused)) ERR_SYSTEM_PAUSED)
        (asserts! (not (is-eq activity-weight 0)) ERR_INVALID_ACTIVITY)
        
        ;; Record the activity
        (map-set activity-records current-activity-id {
            user: caller,
            activity-type: activity-type,
            points-awarded: activity-weight,
            block-height: stacks-block-height,
            description: description
        })
        
        ;; Update user activity history
        (map-set user-activity-history {user: caller, activity-id: current-activity-id} {
            activity-type: activity-type,
            timestamp: stacks-block-height,
            points: activity-weight
        })
        
        ;; Update user profile
        (map-set user-profiles caller (merge user-profile {
            reputation-score: new-reputation,
            last-activity-block: stacks-block-height,
            total-activities: (+ (get total-activities user-profile) u1)
        }))
        
        ;; Check and update milestones
        (unwrap-panic (update-milestones caller new-reputation))
        
        (var-set activity-counter (+ current-activity-id u1))
        (ok new-reputation)
    )
)

;; Submit feedback for another user
(define-public (submit-feedback (target-user principal) (is-positive bool) (comment (string-ascii 200)))
    (let (
        (caller tx-sender)
        (caller-profile (unwrap! (map-get? user-profiles caller) ERR_USER_NOT_FOUND))
        (target-profile (unwrap! (map-get? user-profiles target-user) ERR_USER_NOT_FOUND))
        (feedback-key {from-user: caller, to-user: target-user, block-height: stacks-block-height})
        (existing-feedback (map-get? feedback-records feedback-key))
        (current-reputation (get reputation-score target-profile))
        (decayed-reputation (calculate-decayed-reputation target-user current-reputation (get last-activity-block target-profile)))
        (feedback-points (if is-positive (to-int FEEDBACK_IMPACT) (- (to-int FEEDBACK_IMPACT))))
        (new-reputation (calculate-new-reputation decayed-reputation feedback-points))
    )
        (asserts! (not (var-get system-paused)) ERR_SYSTEM_PAUSED)
        (asserts! (not (is-eq caller target-user)) ERR_SELF_FEEDBACK)
        (asserts! (is-none existing-feedback) ERR_INVALID_FEEDBACK)
        
        ;; Record feedback
        (map-set feedback-records feedback-key {
            is-positive: is-positive,
            comment: comment
        })
        
        ;; Update target user profile
        (map-set user-profiles target-user (merge target-profile {
            reputation-score: new-reputation,
            last-activity-block: stacks-block-height,
            positive-feedback: (if is-positive 
                (+ (get positive-feedback target-profile) u1)
                (get positive-feedback target-profile)
            ),
            negative-feedback: (if is-positive
                (get negative-feedback target-profile)
                (+ (get negative-feedback target-profile) u1)
            )
        }))
        
        ;; Check and update milestones
        (unwrap-panic (update-milestones target-user new-reputation))
        
        (ok new-reputation)
    )
)

;; Update user profile information
(define-public (update-profile (username (string-ascii 50)) (bio (string-ascii 200)))
    (let (
        (caller tx-sender)
        (user-profile (unwrap! (map-get? user-profiles caller) ERR_USER_NOT_FOUND))
    )
        (asserts! (not (var-get system-paused)) ERR_SYSTEM_PAUSED)
        
        (map-set user-profiles caller (merge user-profile {
            username: username,
            bio: bio,
            last-activity-block: stacks-block-height
        }))
        
        (ok true)
    )
)

;; Admin Functions

;; Update activity weight (admin only)
(define-public (update-activity-weight (activity-type uint) (new-weight int))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_NOT_AUTHORIZED)
        (map-set activity-weights activity-type new-weight)
        (ok true)
    )
)

;; Pause/unpause system (admin only)
(define-public (toggle-system-pause)
    (begin
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_NOT_AUTHORIZED)
        (var-set system-paused (not (var-get system-paused)))
        (ok (var-get system-paused))
    )
)

;; Transfer admin rights (admin only)
(define-public (transfer-admin (new-admin principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_NOT_AUTHORIZED)
        (var-set contract-admin new-admin)
        (ok true)
    )
)

;; Read-Only Functions

;; Get user reputation score with decay applied
(define-read-only (get-user-reputation (user principal))
    (let (
        (user-profile (map-get? user-profiles user))
    )
        (match user-profile
            profile (some (calculate-decayed-reputation 
                user 
                (get reputation-score profile) 
                (get last-activity-block profile)
            ))
            none
        )
    )
)

;; Get full user profile
(define-read-only (get-user-profile (user principal))
    (map-get? user-profiles user)
)

;; Get activity record
(define-read-only (get-activity-record (activity-id uint))
    (map-get? activity-records activity-id)
)

;; Get feedback record
(define-read-only (get-feedback-record (from-user principal) (to-user principal) (target-block uint))
    (map-get? feedback-records {from-user: from-user, to-user: to-user, block-height: target-block})
)

;; Get user milestones
(define-read-only (get-user-milestones (user principal))
    (map-get? reputation-milestones user)
)

;; Get activity weight
(define-read-only (get-activity-weight (activity-type uint))
    (map-get? activity-weights activity-type)
)

;; Get system status
(define-read-only (get-system-status)
    {
        is-paused: (var-get system-paused),
        total-users: (var-get total-users),
        total-activities: (var-get activity-counter),
        contract-admin: (var-get contract-admin)
    }
)

;; Check if user is registered
(define-read-only (is-user-registered (user principal))
    (is-some (map-get? user-profiles user))
)

;; Get reputation tier
(define-read-only (get-reputation-tier (reputation-score uint))
    (if (>= reputation-score u2000)
        "Platinum"
        (if (>= reputation-score u1001)
            "Gold"
            (if (>= reputation-score u501)
                "Silver"
                (if (>= reputation-score u101)
                    "Bronze"
                    "New User"
                )
            )
        )
    )
)

;; Private Functions

;; Calculate decayed reputation based on time passed
(define-private (calculate-decayed-reputation (user principal) (current-score uint) (last-block uint))
    (let (
        (blocks-passed (- stacks-block-height last-block))
        (days-passed (/ blocks-passed BLOCKS_PER_DAY))
        (decay-factor (pow DAILY_DECAY_RATE days-passed))
        (decayed-score (/ (* current-score decay-factor) u100))
    )
        (if (> days-passed u0)
            (if (> decayed-score MIN_REPUTATION) decayed-score MIN_REPUTATION)
            current-score
        )
    )
)

;; Calculate new reputation after activity
(define-private (calculate-new-reputation (current-score uint) (points int))
    (let (
        (new-score-int (+ (to-int current-score) points))
        (new-score (to-uint (if (> new-score-int 0) new-score-int 0)))
    )
        (if (> new-score MAX_REPUTATION) MAX_REPUTATION new-score)
    )
)

;; Update milestone achievements
(define-private (update-milestones (user principal) (reputation uint))
    (let (
        (current-milestones (match (map-get? reputation-milestones user)
            milestones milestones
            {
                bronze-achieved: false,
                silver-achieved: false,
                gold-achieved: false,
                platinum-achieved: false
            }
        ))
    )
        (map-set reputation-milestones user {
            bronze-achieved: (or (get bronze-achieved current-milestones) (>= reputation u101)),
            silver-achieved: (or (get silver-achieved current-milestones) (>= reputation u501)),
            gold-achieved: (or (get gold-achieved current-milestones) (>= reputation u1001)),
            platinum-achieved: (or (get platinum-achieved current-milestones) (>= reputation u2000))
        })
        (ok true)
    )
)

