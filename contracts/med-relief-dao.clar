;; MedRelief - Blockchain Emergency Medical DAO
;; A decentralized system for coordinating rapid emergency medical responses

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-already-voted (err u106))
(define-constant err-proposal-closed (err u107))
(define-constant err-not-member (err u108))
(define-constant err-incident-closed (err u109))
(define-constant err-invalid-status (err u110))

;; Data Variables
(define-data-var next-member-id uint u1)
(define-data-var next-incident-id uint u1)
(define-data-var next-proposal-id uint u1)
(define-data-var next-resource-id uint u1)
(define-data-var emergency-fund uint u0)
(define-data-var total-members uint u0)
(define-data-var minimum-reputation uint u10)
(define-data-var proposal-voting-period uint u144) ;; blocks
(define-data-var quorum-percentage uint u30)

;; Data Maps

;; Member Management
(define-map members
  principal
  {
    member-id: uint,
    registered-at: uint,
    reputation: uint,
    skills: (string-ascii 256),
    certification-level: uint,
    total-responses: uint,
    successful-responses: uint,
    active: bool,
    voting-power: uint
  }
)

(define-map member-by-id uint principal)

;; Emergency Incidents
(define-map incidents
  uint
  {
    creator: principal,
    created-at: uint,
    severity: (string-ascii 20),
    location-lat: int,
    location-long: int,
    description: (string-ascii 512),
    status: (string-ascii 20),
    assigned-responder: (optional principal),
    required-resources: (string-ascii 256),
    allocated-funds: uint,
    resolved-at: (optional uint),
    outcome: (string-ascii 256),
    verified: bool
  }
)

(define-map incident-responders
  { incident-id: uint, responder: principal }
  {
    assigned-at: uint,
    accepted: bool,
    response-time: uint
  }
)

;; Governance Proposals
(define-map proposals
  uint
  {
    proposer: principal,
    created-at: uint,
    title: (string-ascii 128),
    description: (string-ascii 512),
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    executed: bool,
    passed: bool,
    proposal-type: (string-ascii 32),
    execution-data: (string-ascii 256)
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool,
    weight: uint,
    voted-at: uint
  }
)

;; Resource Management
(define-map resources
  uint
  {
    resource-type: (string-ascii 64),
    quantity: uint,
    location: (string-ascii 128),
    available: bool,
    allocated-to: (optional uint),
    added-by: principal,
    added-at: uint
  }
)

(define-map donations
  { donor: principal, donation-id: uint }
  {
    amount: uint,
    donated-at: uint,
    purpose: (string-ascii 256)
  }
)

(define-data-var next-donation-id uint u1)

;; Reputation History
(define-map reputation-history
  { member: principal, entry-id: uint }
  {
    change: int,
    reason: (string-ascii 128),
    timestamp: uint,
    related-incident: (optional uint)
  }
)

(define-map member-reputation-entries principal uint)

;; Read-Only Functions

(define-read-only (get-member (member principal))
  (map-get? members member)
)

(define-read-only (get-member-by-id (id uint))
  (match (map-get? member-by-id id)
    member-principal (map-get? members member-principal)
    none
  )
)

(define-read-only (get-incident (incident-id uint))
  (map-get? incidents incident-id)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-resource (resource-id uint))
  (map-get? resources resource-id)
)

(define-read-only (get-emergency-fund)
  (ok (var-get emergency-fund))
)

(define-read-only (get-total-members)
  (ok (var-get total-members))
)

(define-read-only (is-member (address principal))
  (is-some (map-get? members address))
)

(define-read-only (get-voting-power (member principal))
  (match (map-get? members member)
    member-data (ok (get voting-power member-data))
    err-not-member
  )
)

(define-read-only (get-incident-responder (incident-id uint) (responder principal))
  (map-get? incident-responders { incident-id: incident-id, responder: responder })
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (calculate-quorum (total-votes uint))
  (let
    (
      (total (var-get total-members))
      (required-percentage (var-get quorum-percentage))
    )
    (>= (* total-votes u100) (* total required-percentage))
  )
)

;; Public Functions

;; Member Registration
(define-public (register-member (skills (string-ascii 256)) (certification-level uint))
  (let
    (
      (member-id (var-get next-member-id))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? members caller)) err-already-exists)
    (asserts! (<= certification-level u5) err-invalid-input)
    
    (map-set members caller {
      member-id: member-id,
      registered-at: stacks-block-height,
      reputation: u50,
      skills: skills,
      certification-level: certification-level,
      total-responses: u0,
      successful-responses: u0,
      active: true,
      voting-power: u1
    })
    
    (map-set member-by-id member-id caller)
    (var-set next-member-id (+ member-id u1))
    (var-set total-members (+ (var-get total-members) u1))
    
    (ok member-id)
  )
)

;; Update Member Profile
(define-public (update-member-skills (skills (string-ascii 256)) (certification-level uint))
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members caller) err-not-member))
    )
    (asserts! (<= certification-level u5) err-invalid-input)
    
    (map-set members caller (merge member-data {
      skills: skills,
      certification-level: certification-level
    }))
    
    (ok true)
  )
)

;; Create Emergency Incident
(define-public (create-incident 
    (severity (string-ascii 20))
    (location-lat int)
    (location-long int)
    (description (string-ascii 512))
    (required-resources (string-ascii 256))
  )
  (let
    (
      (incident-id (var-get next-incident-id))
      (caller tx-sender)
    )
    (asserts! (is-some (map-get? members caller)) err-not-member)
    
    (map-set incidents incident-id {
      creator: caller,
      created-at: stacks-block-height,
      severity: severity,
      location-lat: location-lat,
      location-long: location-long,
      description: description,
      status: "open",
      assigned-responder: none,
      required-resources: required-resources,
      allocated-funds: u0,
      resolved-at: none,
      outcome: "",
      verified: false
    })
    
    (var-set next-incident-id (+ incident-id u1))
    (ok incident-id)
  )
)

;; Assign Responder to Incident
(define-public (assign-responder (incident-id uint))
  (let
    (
      (caller tx-sender)
      (incident (unwrap! (map-get? incidents incident-id) err-not-found))
      (member-data (unwrap! (map-get? members caller) err-not-member))
    )
    (asserts! (get active member-data) err-unauthorized)
    (asserts! (>= (get reputation member-data) (var-get minimum-reputation)) err-unauthorized)
    (asserts! (is-eq (get status incident) "open") err-incident-closed)
    
    (map-set incidents incident-id (merge incident {
      status: "assigned",
      assigned-responder: (some caller)
    }))
    
    (map-set incident-responders 
      { incident-id: incident-id, responder: caller }
      {
        assigned-at: stacks-block-height,
        accepted: true,
        response-time: u0
      }
    )
    
    (ok true)
  )
)

;; Update Incident Status
(define-public (update-incident-status (incident-id uint) (new-status (string-ascii 20)))
  (let
    (
      (caller tx-sender)
      (incident (unwrap! (map-get? incidents incident-id) err-not-found))
    )
    (asserts! 
      (or 
        (is-eq caller (get creator incident))
        (is-eq (some caller) (get assigned-responder incident))
      )
      err-unauthorized
    )
    
    (map-set incidents incident-id (merge incident {
      status: new-status
    }))
    
    (ok true)
  )
)

;; Resolve Incident
(define-public (resolve-incident (incident-id uint) (outcome (string-ascii 256)) (successful bool))
  (let
    (
      (caller tx-sender)
      (incident (unwrap! (map-get? incidents incident-id) err-not-found))
      (responder (unwrap! (get assigned-responder incident) err-unauthorized))
    )
    (asserts! (is-eq caller responder) err-unauthorized)
    
    (map-set incidents incident-id (merge incident {
      status: "resolved",
      resolved-at: (some stacks-block-height),
      outcome: outcome,
      verified: false
    }))
    
    (try! (update-responder-stats responder successful))
    
    (ok true)
  )
)

;; Verify Incident Resolution
(define-public (verify-incident (incident-id uint) (verified bool))
  (let
    (
      (incident (unwrap! (map-get? incidents incident-id) err-not-found))
      (responder (unwrap! (get assigned-responder incident) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status incident) "resolved") err-invalid-status)
    
    (map-set incidents incident-id (merge incident {
      verified: verified
    }))
    
    (if verified
      (try! (adjust-reputation responder 10 "Verified successful response" (some incident-id)))
      (try! (adjust-reputation responder -5 "Unverified or disputed response" (some incident-id)))
    )
    
    (ok true)
  )
)

;; Create Governance Proposal
(define-public (create-proposal 
    (title (string-ascii 128))
    (description (string-ascii 512))
    (proposal-type (string-ascii 32))
    (execution-data (string-ascii 256))
  )
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (caller tx-sender)
      (member-data (unwrap! (map-get? members caller) err-not-member))
    )
    (asserts! (>= (get reputation member-data) u25) err-unauthorized)
    
    (map-set proposals proposal-id {
      proposer: caller,
      created-at: stacks-block-height,
      title: title,
      description: description,
      voting-ends-at: (+ stacks-block-height (var-get proposal-voting-period)),
      votes-for: u0,
      votes-against: u0,
      total-votes: u0,
      executed: false,
      passed: false,
      proposal-type: proposal-type,
      execution-data: execution-data
    })
    
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Vote on Proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (member-data (unwrap! (map-get? members caller) err-not-member))
      (vote-weight (get voting-power member-data))
    )
    (asserts! (<= stacks-block-height (get voting-ends-at proposal)) err-proposal-closed)
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: caller })) err-already-voted)
    
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: caller }
      {
        vote: vote-for,
        weight: vote-weight,
        voted-at: stacks-block-height
      }
    )
    
    (map-set proposals proposal-id (merge proposal {
      votes-for: (if vote-for (+ (get votes-for proposal) vote-weight) (get votes-for proposal)),
      votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) vote-weight)),
      total-votes: (+ (get total-votes proposal) vote-weight)
    }))
    
    (ok true)
  )
)

;; Execute Proposal
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (quorum-met (calculate-quorum (get total-votes proposal)))
      (passed (> (get votes-for proposal) (get votes-against proposal)))
    )
    (asserts! (> stacks-block-height (get voting-ends-at proposal)) err-proposal-closed)
    (asserts! (not (get executed proposal)) err-already-exists)
    (asserts! quorum-met err-unauthorized)
    
    (map-set proposals proposal-id (merge proposal {
      executed: true,
      passed: passed
    }))
    
    (ok passed)
  )
)

;; Donate to Emergency Fund
(define-public (donate-to-fund (amount uint) (purpose (string-ascii 256)))
  (let
    (
      (caller tx-sender)
      (donation-id (var-get next-donation-id))
    )
    (asserts! (> amount u0) err-invalid-input)
    
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    
    (var-set emergency-fund (+ (var-get emergency-fund) amount))
    
    (map-set donations
      { donor: caller, donation-id: donation-id }
      {
        amount: amount,
        donated-at: stacks-block-height,
        purpose: purpose
      }
    )
    
    (var-set next-donation-id (+ donation-id u1))
    (ok donation-id)
  )
)

;; Allocate Funds to Incident
(define-public (allocate-funds (incident-id uint) (amount uint))
  (let
    (
      (incident (unwrap! (map-get? incidents incident-id) err-not-found))
      (current-fund (var-get emergency-fund))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount current-fund) err-insufficient-funds)
    (asserts! (is-eq (get status incident) "assigned") err-invalid-status)
    
    (map-set incidents incident-id (merge incident {
      allocated-funds: (+ (get allocated-funds incident) amount)
    }))
    
    (var-set emergency-fund (- current-fund amount))
    (ok true)
  )
)

;; Add Resource
(define-public (add-resource 
    (resource-type (string-ascii 64))
    (quantity uint)
    (location (string-ascii 128))
  )
  (let
    (
      (resource-id (var-get next-resource-id))
      (caller tx-sender)
    )
    (asserts! (is-some (map-get? members caller)) err-not-member)
    
    (map-set resources resource-id {
      resource-type: resource-type,
      quantity: quantity,
      location: location,
      available: true,
      allocated-to: none,
      added-by: caller,
      added-at: stacks-block-height
    })
    
    (var-set next-resource-id (+ resource-id u1))
    (ok resource-id)
  )
)

;; Allocate Resource to Incident
(define-public (allocate-resource (resource-id uint) (incident-id uint))
  (let
    (
      (resource (unwrap! (map-get? resources resource-id) err-not-found))
      (incident (unwrap! (map-get? incidents incident-id) err-not-found))
    )
    (asserts! (get available resource) err-invalid-status)
    (asserts! 
      (or
        (is-eq tx-sender contract-owner)
        (is-eq (some tx-sender) (get assigned-responder incident))
      )
      err-unauthorized
    )
    
    (map-set resources resource-id (merge resource {
      available: false,
      allocated-to: (some incident-id)
    }))
    
    (ok true)
  )
)

;; Adjust Reputation
(define-public (adjust-reputation (member principal) (change int) (reason (string-ascii 128)) (incident-id (optional uint)))
  (let
    (
      (member-data (unwrap! (map-get? members member) err-not-member))
      (current-reputation (get reputation member-data))
      (new-reputation (if (< change 0)
        (if (> (to-uint (- 0 change)) current-reputation)
          u0
          (- current-reputation (to-uint (- 0 change)))
        )
        (+ current-reputation (to-uint change))
      ))
      (entry-count (default-to u0 (map-get? member-reputation-entries member)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set members member (merge member-data {
      reputation: new-reputation,
      voting-power: (/ new-reputation u10)
    }))
    
    (map-set reputation-history
      { member: member, entry-id: entry-count }
      {
        change: change,
        reason: reason,
        timestamp: stacks-block-height,
        related-incident: incident-id
      }
    )
    
    (map-set member-reputation-entries member (+ entry-count u1))
    (ok new-reputation)
  )
)

;; Private Functions

(define-private (update-responder-stats (responder principal) (successful bool))
  (let
    (
      (member-data (unwrap! (map-get? members responder) err-not-member))
    )
    (map-set members responder (merge member-data {
      total-responses: (+ (get total-responses member-data) u1),
      successful-responses: (if successful 
        (+ (get successful-responses member-data) u1)
        (get successful-responses member-data)
      )
    }))
    (ok true)
  )
)

;; Initialize contract
(begin
  (var-set emergency-fund u0)
)

;; title: med-relief-dao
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

