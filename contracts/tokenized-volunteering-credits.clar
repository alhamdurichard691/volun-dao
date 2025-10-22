;; VolunDAO - Tokenized Volunteering Credits Smart Contract
;; A decentralized platform for creating, tracking, and trading volunteering credits

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_OWNER_ONLY (err u100))
(define-constant ERR_NOT_AUTHORIZED (err u101))
(define-constant ERR_ORGANIZATION_NOT_FOUND (err u102))
(define-constant ERR_TASK_NOT_FOUND (err u103))
(define-constant ERR_INSUFFICIENT_BALANCE (err u104))
(define-constant ERR_INVALID_AMOUNT (err u105))
(define-constant ERR_TASK_ALREADY_COMPLETED (err u106))
(define-constant ERR_ORGANIZATION_ALREADY_EXISTS (err u107))
(define-constant ERR_TASK_NOT_VERIFIED (err u108))
(define-constant ERR_INVALID_RECIPIENT (err u109))
(define-constant ERR_SELF_TRANSFER (err u110))

;; Token Details
(define-constant TOKEN_NAME "VolunDAO Credits")
(define-constant TOKEN_SYMBOL "VDC")
(define-constant TOKEN_DECIMALS u6)

;; Data Variables
(define-data-var total-supply uint u0)
(define-data-var next-organization-id uint u1)
(define-data-var next-task-id uint u1)

;; Data Maps

;; Token balances
(define-map token-balances principal uint)

;; Organization registry
(define-map organizations
  uint
  {
    owner: principal,
    name: (string-ascii 50),
    description: (string-ascii 200),
    total-credits-issued: uint,
    active: bool,
    verified: bool
  }
)

;; Organization lookup by principal
(define-map organization-principals principal uint)

;; Task registry
(define-map tasks
  uint
  {
    organization-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 300),
    credit-reward: uint,
    max-volunteers: uint,
    current-volunteers: uint,
    deadline: uint,
    active: bool,
    created-at: uint
  }
)

;; Task completions
(define-map task-completions
  { task-id: uint, volunteer: principal }
  {
    completed-at: uint,
    verified: bool,
    evidence: (string-ascii 500),
    credits-awarded: uint
  }
)

;; Volunteer profiles
(define-map volunteer-profiles
  principal
  {
    total-tasks-completed: uint,
    total-credits-earned: uint,
    reputation-score: uint,
    joined-at: uint
  }
)

;; Token allowances for transfers
(define-map token-allowances
  { owner: principal, spender: principal }
  uint
)

;; Read-only functions

;; Get token info
(define-read-only (get-name)
  (ok TOKEN_NAME)
)

(define-read-only (get-symbol)
  (ok TOKEN_SYMBOL)
)

(define-read-only (get-decimals)
  (ok TOKEN_DECIMALS)
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

;; Get token balance
(define-read-only (get-balance (account principal))
  (ok (default-to u0 (map-get? token-balances account)))
)

;; Get organization details
(define-read-only (get-organization (org-id uint))
  (ok (map-get? organizations org-id))
)

;; Get organization by principal
(define-read-only (get-organization-by-principal (owner principal))
  (match (map-get? organization-principals owner)
    org-id (get-organization org-id)
    (ok none)
  )
)

;; Get task details
(define-read-only (get-task (task-id uint))
  (ok (map-get? tasks task-id))
)

;; Get task completion status
(define-read-only (get-task-completion (task-id uint) (volunteer principal))
  (ok (map-get? task-completions { task-id: task-id, volunteer: volunteer }))
)

;; Get volunteer profile
(define-read-only (get-volunteer-profile (volunteer principal))
  (ok (map-get? volunteer-profiles volunteer))
)

;; Get allowance
(define-read-only (get-allowance (owner principal) (spender principal))
  (ok (default-to u0 (map-get? token-allowances { owner: owner, spender: spender })))
)

;; Check if principal is organization owner
(define-read-only (is-organization-owner (principal principal))
  (is-some (map-get? organization-principals principal))
)

;; Private functions

;; Update token balance
(define-private (set-balance (account principal) (amount uint))
  (begin
    (map-set token-balances account amount)
    true
  )
)

;; Mint tokens to account
(define-private (mint-tokens (to principal) (amount uint))
  (let
    (
      (current-balance (unwrap-panic (get-balance to)))
      (new-balance (+ current-balance amount))
      (new-total-supply (+ (var-get total-supply) amount))
    )
    (set-balance to new-balance)
    (var-set total-supply new-total-supply)
    (print {
      event: "mint",
      recipient: to,
      amount: amount,
      new-balance: new-balance
    })
    (ok true)
  )
)

;; Burn tokens from account
(define-private (burn-tokens (from principal) (amount uint))
  (let
    (
      (current-balance (unwrap-panic (get-balance from)))
      (new-balance (- current-balance amount))
      (new-total-supply (- (var-get total-supply) amount))
    )
    (asserts! (>= current-balance amount) ERR_INSUFFICIENT_BALANCE)
    (set-balance from new-balance)
    (var-set total-supply new-total-supply)
    (print {
      event: "burn",
      from: from,
      amount: amount,
      new-balance: new-balance
    })
    (ok true)
  )
)

;; Initialize volunteer profile if it doesn't exist
(define-private (init-volunteer-profile (volunteer principal))
  (match (map-get? volunteer-profiles volunteer)
    existing-profile true
    (begin
      (map-set volunteer-profiles volunteer {
        total-tasks-completed: u0,
        total-credits-earned: u0,
        reputation-score: u100, ;; Start with base reputation of 100
        joined-at: stacks-block-height
      })
      true
    )
  )
)

;; Public functions

;; Register a new organization
(define-public (register-organization (name (string-ascii 50)) (description (string-ascii 200)))
  (let
    (
      (org-id (var-get next-organization-id))
    )
    ;; Check if organization already exists for this principal
    (asserts! (is-none (map-get? organization-principals tx-sender)) ERR_ORGANIZATION_ALREADY_EXISTS)
    
    ;; Create organization
    (map-set organizations org-id {
      owner: tx-sender,
      name: name,
      description: description,
      total-credits-issued: u0,
      active: true,
      verified: false ;; Organizations start unverified
    })
    
    ;; Map principal to organization ID
    (map-set organization-principals tx-sender org-id)
    
    ;; Increment next organization ID
    (var-set next-organization-id (+ org-id u1))
    
    (print {
      event: "organization-registered",
      org-id: org-id,
      owner: tx-sender,
      name: name
    })
    
    (ok org-id)
  )
)

;; Verify an organization (only contract owner can do this)
(define-public (verify-organization (org-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_OWNER_ONLY)
    
    (match (map-get? organizations org-id)
      org-data
      (begin
        (map-set organizations org-id (merge org-data { verified: true }))
        (print {
          event: "organization-verified",
          org-id: org-id
        })
        (ok true)
      )
      ERR_ORGANIZATION_NOT_FOUND
    )
  )
)

;; Create a new volunteer task
(define-public (create-task 
  (title (string-ascii 100))
  (description (string-ascii 300))
  (credit-reward uint)
  (max-volunteers uint)
  (deadline uint)
)
  (let
    (
      (task-id (var-get next-task-id))
    )
    ;; Get organization ID for sender
    (match (map-get? organization-principals tx-sender)
      org-id
      (begin
        ;; Verify organization exists and is active
        (match (map-get? organizations org-id)
          org-data
          (begin
            (asserts! (get active org-data) ERR_NOT_AUTHORIZED)
            (asserts! (> credit-reward u0) ERR_INVALID_AMOUNT)
            (asserts! (> max-volunteers u0) ERR_INVALID_AMOUNT)
            
            ;; Create task
            (map-set tasks task-id {
              organization-id: org-id,
              title: title,
              description: description,
              credit-reward: credit-reward,
              max-volunteers: max-volunteers,
              current-volunteers: u0,
              deadline: deadline,
              active: true,
              created-at: stacks-block-height
            })
            
            ;; Increment next task ID
            (var-set next-task-id (+ task-id u1))
            
            (print {
              event: "task-created",
              task-id: task-id,
              org-id: org-id,
              title: title,
              credit-reward: credit-reward
            })
            
            (ok task-id)
          )
          ERR_ORGANIZATION_NOT_FOUND
        )
      )
      ERR_NOT_AUTHORIZED
    )
  )
)

;; Complete a task as a volunteer
(define-public (complete-task (task-id uint) (evidence (string-ascii 500)))
  (match (map-get? tasks task-id)
    task-data
    (begin
      ;; Check if task is active and not at capacity
      (asserts! (get active task-data) ERR_TASK_NOT_FOUND)
      (asserts! (< (get current-volunteers task-data) (get max-volunteers task-data)) ERR_NOT_AUTHORIZED)
      (asserts! (> (get deadline task-data) stacks-block-height) ERR_NOT_AUTHORIZED)
      
      ;; Check if volunteer hasn't already completed this task
      (asserts! (is-none (map-get? task-completions { task-id: task-id, volunteer: tx-sender })) ERR_TASK_ALREADY_COMPLETED)
      
      ;; Initialize volunteer profile if needed
      (init-volunteer-profile tx-sender)
      
      ;; Record task completion
      (map-set task-completions { task-id: task-id, volunteer: tx-sender } {
        completed-at: stacks-block-height,
        verified: false, ;; Needs organization verification
        evidence: evidence,
        credits-awarded: u0
      })
      
      ;; Update task volunteer count
      (map-set tasks task-id (merge task-data {
        current-volunteers: (+ (get current-volunteers task-data) u1)
      }))
      
      (print {
        event: "task-completed",
        task-id: task-id,
        volunteer: tx-sender,
        evidence: evidence
      })
      
      (ok true)
    )
    ERR_TASK_NOT_FOUND
  )
)

;; Verify task completion and award credits (organization only)
(define-public (verify-task-completion (task-id uint) (volunteer principal))
  (match (map-get? tasks task-id)
    task-data
    (begin
      ;; Check if sender is the organization owner for this task
      (match (map-get? organizations (get organization-id task-data))
        org-data
        (begin
          (asserts! (is-eq tx-sender (get owner org-data)) ERR_NOT_AUTHORIZED)
          
          ;; Get task completion record
          (match (map-get? task-completions { task-id: task-id, volunteer: volunteer })
            completion-data
            (begin
              (asserts! (not (get verified completion-data)) ERR_TASK_ALREADY_COMPLETED)
              
              ;; Update completion record
              (map-set task-completions { task-id: task-id, volunteer: volunteer }
                (merge completion-data {
                  verified: true,
                  credits-awarded: (get credit-reward task-data)
                })
              )
              
              ;; Award credits to volunteer
              (unwrap-panic (mint-tokens volunteer (get credit-reward task-data)))
              
              ;; Update organization stats
              (map-set organizations (get organization-id task-data)
                (merge org-data {
                  total-credits-issued: (+ (get total-credits-issued org-data) (get credit-reward task-data))
                })
              )
              
              ;; Update volunteer stats
              (match (map-get? volunteer-profiles volunteer)
                profile-data
                (map-set volunteer-profiles volunteer
                  (merge profile-data {
                    total-tasks-completed: (+ (get total-tasks-completed profile-data) u1),
                    total-credits-earned: (+ (get total-credits-earned profile-data) (get credit-reward task-data)),
                    reputation-score: (+ (get reputation-score profile-data) u10)
                  })
                )
                false ;; Should not happen due to init-volunteer-profile
              )
              
              (print {
                event: "task-verified",
                task-id: task-id,
                volunteer: volunteer,
                credits-awarded: (get credit-reward task-data)
              })
              
              (ok true)
            )
            ERR_TASK_NOT_FOUND
          )
        )
        ERR_ORGANIZATION_NOT_FOUND
      )
    )
    ERR_TASK_NOT_FOUND
  )
)

;; Transfer credits between users
(define-public (transfer (amount uint) (to principal))
  (let
    (
      (sender-balance (unwrap-panic (get-balance tx-sender)))
      (recipient-balance (unwrap-panic (get-balance to)))
    )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (not (is-eq tx-sender to)) ERR_SELF_TRANSFER)
    (asserts! (>= sender-balance amount) ERR_INSUFFICIENT_BALANCE)
    
    ;; Update balances
    (set-balance tx-sender (- sender-balance amount))
    (set-balance to (+ recipient-balance amount))
    
    (print {
      event: "transfer",
      from: tx-sender,
      to: to,
      amount: amount
    })
    
    (ok true)
  )
)

;; Burn credits (for rewards redemption)
(define-public (burn (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (unwrap-panic (burn-tokens tx-sender amount))
    
    ;; Update volunteer stats
    (match (map-get? volunteer-profiles tx-sender)
      profile-data
      (map-set volunteer-profiles tx-sender
        (merge profile-data {
          reputation-score: (+ (get reputation-score profile-data) u5)
        })
      )
      false
    )
    
    (print {
      event: "credits-burned",
      user: tx-sender,
      amount: amount
    })
    
    (ok true)
  )
)

;; Emergency functions (owner only)

;; Pause/unpause organization
(define-public (set-organization-status (org-id uint) (active bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_OWNER_ONLY)
    
    (match (map-get? organizations org-id)
      org-data
      (begin
        (map-set organizations org-id (merge org-data { active: active }))
        (print {
          event: "organization-status-changed",
          org-id: org-id,
          active: active
        })
        (ok true)
      )
      ERR_ORGANIZATION_NOT_FOUND
    )
  )
)

;; Pause/unpause task
(define-public (set-task-status (task-id uint) (active bool))
  (match (map-get? tasks task-id)
    task-data
    (begin
      ;; Check if sender is contract owner OR organization owner
      (match (map-get? organizations (get organization-id task-data))
        org-data
        (begin
          (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-eq tx-sender (get owner org-data))) ERR_NOT_AUTHORIZED)
          
          (map-set tasks task-id (merge task-data { active: active }))
          (print {
            event: "task-status-changed",
            task-id: task-id,
            active: active
          })
          (ok true)
        )
        ERR_ORGANIZATION_NOT_FOUND
      )
    )
    ERR_TASK_NOT_FOUND
  )
)

;; title: tokenized-volunteering-credits
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

