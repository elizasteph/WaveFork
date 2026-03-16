;; WaveFork - Fan-governed playlist engine
;; Surfaces community-ranked tracks and collaborative listening queues
;; Written in Clarity 2+ for the Stacks blockchain

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-TRACK-NOT-FOUND       (err u101))
(define-constant ERR-PLAYLIST-NOT-FOUND    (err u102))
(define-constant ERR-ALREADY-VOTED         (err u103))
(define-constant ERR-INVALID-PARAMS        (err u104))
(define-constant ERR-QUEUE-FULL            (err u105))
(define-constant ERR-ALREADY-IN-QUEUE      (err u106))
(define-constant ERR-NOT-IN-QUEUE          (err u107))
(define-constant ERR-PLAYLIST-LOCKED       (err u108))
(define-constant ERR-TRACK-EXISTS          (err u109))
(define-constant ERR-NOT-MEMBER            (err u110))
(define-constant ERR-ALREADY-MEMBER        (err u111))
(define-constant ERR-STALE-PROPOSAL        (err u112))
(define-constant ERR-PROPOSAL-NOT-FOUND    (err u113))
(define-constant ERR-ALREADY-FINALIZED     (err u114))
(define-constant ERR-BELOW-THRESHOLD       (err u115))

;; Max tracks per playlist queue
(define-constant MAX-QUEUE-SIZE u50)

;; Governance: proposal voting window in blocks (~7 days at ~10 min/block)
(define-constant PROPOSAL-DURATION u1008)

;; Minimum approval ratio (basis points, 5100 = 51%)
(define-constant MIN-APPROVAL-BPS u5100)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var track-nonce    uint u0)
(define-data-var playlist-nonce uint u0)
(define-data-var proposal-nonce uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; --- Tracks ---
(define-map tracks
  { track-id: uint }
  {
    submitter:    principal,
    title:        (string-ascii 128),
    uri:          (string-ascii 256),   ;; IPFS / URL pointing to audio metadata
    genre:        (string-ascii 32),
    upvotes:      uint,
    downvotes:    uint,
    submitted-at: uint,                 ;; stacks-block-height at submission
    active:       bool
  }
)

;; Prevent duplicate URIs
(define-map track-uri-index
  { uri: (string-ascii 256) }
  { track-id: uint }
)

;; Per-user per-track vote record
(define-map track-votes
  { track-id: uint, voter: principal }
  { vote: int }  ;; 1 = upvote, -1 = downvote
)

;; --- Playlists ---
(define-map playlists
  { playlist-id: uint }
  {
    owner:        principal,
    title:        (string-ascii 128),
    description:  (string-ascii 256),
    created-at:   uint,
    locked:       bool,   ;; when true, only governance can mutate
    member-count: uint
  }
)

;; Members allowed to collaborate on a playlist
(define-map playlist-members
  { playlist-id: uint, member: principal }
  { joined-at: uint }
)

;; Ordered queue size tracker
(define-map playlist-queue-size
  { playlist-id: uint }
  { size: uint }
)

;; Ordered queue of track IDs for a playlist
(define-map playlist-queue
  { playlist-id: uint, position: uint }
  { track-id: uint, added-by: principal, added-at: uint }
)

;; Reverse index: is a track already in a playlist queue?
(define-map playlist-track-index
  { playlist-id: uint, track-id: uint }
  { position: uint }
)

;; Per-user per-playlist queue-item vote (for in-queue ranking)
(define-map queue-votes
  { playlist-id: uint, track-id: uint, voter: principal }
  { vote: int }
)

(define-map queue-track-score
  { playlist-id: uint, track-id: uint }
  { score: int }
)

;; --- Governance Proposals ---
;; Proposals allow members to vote on mutating locked playlists
(define-map proposals
  { proposal-id: uint }
  {
    playlist-id: uint,
    proposer:    principal,
    action:      (string-ascii 16),  ;; "add-track" | "remove-track" | "lock" | "unlock"
    track-id:    uint,               ;; 0 when action is "lock" or "unlock"
    yes-votes:   uint,
    no-votes:    uint,
    created-at:  uint,
    finalized:   bool,
    passed:      bool
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote: bool }  ;; true = yes, false = no
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-playlist-member (playlist-id uint) (user principal))
  (is-some (map-get? playlist-members { playlist-id: playlist-id, member: user }))
)

(define-private (get-queue-size (playlist-id uint))
  (default-to u0
    (get size (map-get? playlist-queue-size { playlist-id: playlist-id })))
)

(define-private (set-queue-size (playlist-id uint) (new-size uint))
  (map-set playlist-queue-size { playlist-id: playlist-id } { size: new-size })
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-track (track-id uint))
  (map-get? tracks { track-id: track-id })
)

(define-read-only (get-playlist (playlist-id uint))
  (map-get? playlists { playlist-id: playlist-id })
)

(define-read-only (get-queue-entry (playlist-id uint) (position uint))
  (map-get? playlist-queue { playlist-id: playlist-id, position: position })
)

(define-read-only (get-playlist-queue-length (playlist-id uint))
  (get-queue-size playlist-id)
)

(define-read-only (get-track-vote (track-id uint) (voter principal))
  (map-get? track-votes { track-id: track-id, voter: voter })
)

(define-read-only (get-queue-vote (playlist-id uint) (track-id uint) (voter principal))
  (map-get? queue-votes { playlist-id: playlist-id, track-id: track-id, voter: voter })
)

(define-read-only (get-queue-track-score (playlist-id uint) (track-id uint))
  (default-to { score: 0 }
    (map-get? queue-track-score { playlist-id: playlist-id, track-id: track-id }))
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (is-member (playlist-id uint) (user principal))
  (is-playlist-member playlist-id user)
)

(define-read-only (track-in-playlist (playlist-id uint) (track-id uint))
  (is-some (map-get? playlist-track-index { playlist-id: playlist-id, track-id: track-id }))
)

(define-read-only (get-track-net-score (track-id uint))
  (match (map-get? tracks { track-id: track-id })
    track (ok (- (to-int (get upvotes track)) (to-int (get downvotes track))))
    ERR-TRACK-NOT-FOUND)
)

(define-read-only (get-current-block)
  stacks-block-height
)

;; ============================================================
;; TRACK MANAGEMENT
;; ============================================================

;; Submit a new track to the global catalogue
(define-public (submit-track
    (title (string-ascii 128))
    (uri   (string-ascii 256))
    (genre (string-ascii 32)))
  (let
    (
      (new-id (+ (var-get track-nonce) u1))
    )
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len uri)   u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? track-uri-index { uri: uri })) ERR-TRACK-EXISTS)
    (map-set tracks
      { track-id: new-id }
      {
        submitter:    tx-sender,
        title:        title,
        uri:          uri,
        genre:        genre,
        upvotes:      u0,
        downvotes:    u0,
        submitted-at: stacks-block-height,
        active:       true
      }
    )
    (map-set track-uri-index { uri: uri } { track-id: new-id })
    (var-set track-nonce new-id)
    (ok new-id)
  )
)

;; Upvote a track in the global catalogue
(define-public (upvote-track (track-id uint))
  (let
    (
      (track         (unwrap! (map-get? tracks { track-id: track-id }) ERR-TRACK-NOT-FOUND))
      (existing-vote (map-get? track-votes { track-id: track-id, voter: tx-sender }))
    )
    (asserts! (get active track)  ERR-TRACK-NOT-FOUND)
    (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)
    (map-set track-votes { track-id: track-id, voter: tx-sender } { vote: 1 })
    (map-set tracks { track-id: track-id }
      (merge track { upvotes: (+ (get upvotes track) u1) }))
    (ok true)
  )
)

;; Downvote a track in the global catalogue
(define-public (downvote-track (track-id uint))
  (let
    (
      (track         (unwrap! (map-get? tracks { track-id: track-id }) ERR-TRACK-NOT-FOUND))
      (existing-vote (map-get? track-votes { track-id: track-id, voter: tx-sender }))
    )
    (asserts! (get active track)  ERR-TRACK-NOT-FOUND)
    (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)
    (map-set track-votes { track-id: track-id, voter: tx-sender } { vote: -1 })
    (map-set tracks { track-id: track-id }
      (merge track { downvotes: (+ (get downvotes track) u1) }))
    (ok true)
  )
)

;; Deactivate a track (original submitter or contract owner only)
(define-public (deactivate-track (track-id uint))
  (let ((track (unwrap! (map-get? tracks { track-id: track-id }) ERR-TRACK-NOT-FOUND)))
    (asserts!
      (or (is-eq tx-sender (get submitter track))
          (is-eq tx-sender CONTRACT-OWNER))
      ERR-NOT-AUTHORIZED)
    (map-set tracks { track-id: track-id } (merge track { active: false }))
    (ok true)
  )
)

;; ============================================================
;; PLAYLIST MANAGEMENT
;; ============================================================

;; Create a new playlist; creator automatically becomes first member
(define-public (create-playlist
    (title       (string-ascii 128))
    (description (string-ascii 256)))
  (let
    (
      (new-id (+ (var-get playlist-nonce) u1))
    )
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (map-set playlists
      { playlist-id: new-id }
      {
        owner:        tx-sender,
        title:        title,
        description:  description,
        created-at:   stacks-block-height,
        locked:       false,
        member-count: u1
      }
    )
    (map-set playlist-members
      { playlist-id: new-id, member: tx-sender }
      { joined-at: stacks-block-height }
    )
    (set-queue-size new-id u0)
    (var-set playlist-nonce new-id)
    (ok new-id)
  )
)

;; Playlist owner invites a new collaborator
(define-public (add-member (playlist-id uint) (new-member principal))
  (let ((playlist (unwrap! (map-get? playlists { playlist-id: playlist-id }) ERR-PLAYLIST-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner playlist)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-playlist-member playlist-id new-member)) ERR-ALREADY-MEMBER)
    (map-set playlist-members
      { playlist-id: playlist-id, member: new-member }
      { joined-at: stacks-block-height }
    )
    (map-set playlists { playlist-id: playlist-id }
      (merge playlist { member-count: (+ (get member-count playlist) u1) }))
    (ok true)
  )
)

;; Member voluntarily leaves a playlist
(define-public (leave-playlist (playlist-id uint))
  (let ((playlist (unwrap! (map-get? playlists { playlist-id: playlist-id }) ERR-PLAYLIST-NOT-FOUND)))
    (asserts! (is-playlist-member playlist-id tx-sender) ERR-NOT-MEMBER)
    ;; The owner cannot leave - they must transfer ownership first
    (asserts! (not (is-eq tx-sender (get owner playlist))) ERR-NOT-AUTHORIZED)
    (map-delete playlist-members { playlist-id: playlist-id, member: tx-sender })
    (map-set playlists { playlist-id: playlist-id }
      (merge playlist { member-count: (- (get member-count playlist) u1) }))
    (ok true)
  )
)

;; Transfer playlist ownership to another member
(define-public (transfer-ownership (playlist-id uint) (new-owner principal))
  (let ((playlist (unwrap! (map-get? playlists { playlist-id: playlist-id }) ERR-PLAYLIST-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner playlist)) ERR-NOT-AUTHORIZED)
    (asserts! (is-playlist-member playlist-id new-owner) ERR-NOT-MEMBER)
    (map-set playlists { playlist-id: playlist-id }
      (merge playlist { owner: new-owner }))
    (ok true)
  )
)

;; Lock a playlist so all changes require governance proposals
(define-public (lock-playlist (playlist-id uint))
  (let ((playlist (unwrap! (map-get? playlists { playlist-id: playlist-id }) ERR-PLAYLIST-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner playlist)) ERR-NOT-AUTHORIZED)
    (map-set playlists { playlist-id: playlist-id } (merge playlist { locked: true }))
    (ok true)
  )
)

;; ============================================================
;; QUEUE MANAGEMENT
;; ============================================================

;; Add a track to a playlist queue (members only, unlocked playlists)
(define-public (enqueue-track (playlist-id uint) (track-id uint))
  (let
    (
      (playlist (unwrap! (map-get? playlists { playlist-id: playlist-id }) ERR-PLAYLIST-NOT-FOUND))
      (track    (unwrap! (map-get? tracks { track-id: track-id }) ERR-TRACK-NOT-FOUND))
      (q-size   (get-queue-size playlist-id))
    )
    (asserts! (get active track)                          ERR-TRACK-NOT-FOUND)
    (asserts! (is-playlist-member playlist-id tx-sender) ERR-NOT-MEMBER)
    (asserts! (not (get locked playlist))                 ERR-PLAYLIST-LOCKED)
    (asserts! (< q-size MAX-QUEUE-SIZE)                  ERR-QUEUE-FULL)
    (asserts!
      (is-none (map-get? playlist-track-index { playlist-id: playlist-id, track-id: track-id }))
      ERR-ALREADY-IN-QUEUE)
    (map-set playlist-queue
      { playlist-id: playlist-id, position: q-size }
      { track-id: track-id, added-by: tx-sender, added-at: stacks-block-height }
    )
    (map-set playlist-track-index
      { playlist-id: playlist-id, track-id: track-id }
      { position: q-size }
    )
    (map-set queue-track-score
      { playlist-id: playlist-id, track-id: track-id }
      { score: 0 }
    )
    (set-queue-size playlist-id (+ q-size u1))
    (ok q-size)
  )
)

;; Remove a track from the queue (adder, playlist owner, or contract owner; unlocked only)
(define-public (dequeue-track (playlist-id uint) (track-id uint))
  (let
    (
      (playlist  (unwrap! (map-get? playlists { playlist-id: playlist-id }) ERR-PLAYLIST-NOT-FOUND))
      (idx-entry (unwrap! (map-get? playlist-track-index { playlist-id: playlist-id, track-id: track-id }) ERR-NOT-IN-QUEUE))
      (position  (get position idx-entry))
      (q-size    (get-queue-size playlist-id))
      (entry     (unwrap! (map-get? playlist-queue { playlist-id: playlist-id, position: position }) ERR-NOT-IN-QUEUE))
    )
    (asserts! (not (get locked playlist)) ERR-PLAYLIST-LOCKED)
    (asserts!
      (or (is-eq tx-sender (get added-by entry))
          (is-eq tx-sender (get owner playlist))
          (is-eq tx-sender CONTRACT-OWNER))
      ERR-NOT-AUTHORIZED)
    (let ((last-pos (- q-size u1)))
      (if (is-eq position last-pos)
        ;; Removing the last item - just delete it
        (map-delete playlist-queue { playlist-id: playlist-id, position: position })
        ;; Swap last item into the vacated slot to keep the list compact
        (let ((last-entry (unwrap! (map-get? playlist-queue { playlist-id: playlist-id, position: last-pos }) ERR-NOT-IN-QUEUE)))
          (map-set playlist-queue
            { playlist-id: playlist-id, position: position }
            last-entry
          )
          (map-set playlist-track-index
            { playlist-id: playlist-id, track-id: (get track-id last-entry) }
            { position: position }
          )
          (map-delete playlist-queue { playlist-id: playlist-id, position: last-pos })
        )
      )
    )
    (map-delete playlist-track-index { playlist-id: playlist-id, track-id: track-id })
    (map-delete queue-track-score    { playlist-id: playlist-id, track-id: track-id })
    (set-queue-size playlist-id (- q-size u1))
    (ok true)
  )
)

;; Upvote a track that is inside a specific playlist queue
(define-public (upvote-queue-track (playlist-id uint) (track-id uint))
  (let
    (
      (existing    (map-get? queue-votes { playlist-id: playlist-id, track-id: track-id, voter: tx-sender }))
      (score-entry (default-to { score: 0 }
                    (map-get? queue-track-score { playlist-id: playlist-id, track-id: track-id })))
    )
    (asserts! (is-playlist-member playlist-id tx-sender) ERR-NOT-MEMBER)
    (asserts!
      (is-some (map-get? playlist-track-index { playlist-id: playlist-id, track-id: track-id }))
      ERR-NOT-IN-QUEUE)
    (asserts! (is-none existing) ERR-ALREADY-VOTED)
    (map-set queue-votes
      { playlist-id: playlist-id, track-id: track-id, voter: tx-sender }
      { vote: 1 }
    )
    (map-set queue-track-score
      { playlist-id: playlist-id, track-id: track-id }
      { score: (+ (get score score-entry) 1) }
    )
    (ok true)
  )
)

;; Downvote a track that is inside a specific playlist queue
(define-public (downvote-queue-track (playlist-id uint) (track-id uint))
  (let
    (
      (existing    (map-get? queue-votes { playlist-id: playlist-id, track-id: track-id, voter: tx-sender }))
      (score-entry (default-to { score: 0 }
                    (map-get? queue-track-score { playlist-id: playlist-id, track-id: track-id })))
    )
    (asserts! (is-playlist-member playlist-id tx-sender) ERR-NOT-MEMBER)
    (asserts!
      (is-some (map-get? playlist-track-index { playlist-id: playlist-id, track-id: track-id }))
      ERR-NOT-IN-QUEUE)
    (asserts! (is-none existing) ERR-ALREADY-VOTED)
    (map-set queue-votes
      { playlist-id: playlist-id, track-id: track-id, voter: tx-sender }
      { vote: -1 }
    )
    (map-set queue-track-score
      { playlist-id: playlist-id, track-id: track-id }
      { score: (- (get score score-entry) 1) }
    )
    (ok true)
  )
)

;; ============================================================
;; GOVERNANCE - PROPOSALS
;; ============================================================

;; Create a proposal to mutate a playlist (required for locked playlists)
;; Valid actions: "add-track", "remove-track", "lock", "unlock"
(define-public (create-proposal
    (playlist-id uint)
    (action      (string-ascii 16))
    (track-id    uint))
  (let
    (
      (playlist (unwrap! (map-get? playlists { playlist-id: playlist-id }) ERR-PLAYLIST-NOT-FOUND))
      (new-id   (+ (var-get proposal-nonce) u1))
    )
    (asserts! (is-playlist-member playlist-id tx-sender) ERR-NOT-MEMBER)
    (asserts!
      (or (is-eq action "add-track")
          (is-eq action "remove-track")
          (is-eq action "lock")
          (is-eq action "unlock"))
      ERR-INVALID-PARAMS)
    ;; For track actions, referenced track must exist
    (if (or (is-eq action "add-track") (is-eq action "remove-track"))
      (asserts! (is-some (map-get? tracks { track-id: track-id })) ERR-TRACK-NOT-FOUND)
      true
    )
    (map-set proposals
      { proposal-id: new-id }
      {
        playlist-id: playlist-id,
        proposer:    tx-sender,
        action:      action,
        track-id:    track-id,
        yes-votes:   u1,    ;; proposer auto-casts yes vote
        no-votes:    u0,
        created-at:  stacks-block-height,
        finalized:   false,
        passed:      false
      }
    )
    ;; Record the proposer's automatic yes vote
    (map-set proposal-votes
      { proposal-id: new-id, voter: tx-sender }
      { vote: true }
    )
    (var-set proposal-nonce new-id)
    (ok new-id)
  )
)

;; Cast a vote on an open proposal (members only, within voting window)
(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (existing (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender }))
    )
    (asserts! (not (get finalized proposal)) ERR-ALREADY-FINALIZED)
    (asserts!
      (< stacks-block-height (+ (get created-at proposal) PROPOSAL-DURATION))
      ERR-STALE-PROPOSAL)
    (asserts! (is-playlist-member (get playlist-id proposal) tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-none existing) ERR-ALREADY-VOTED)
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote }
    )
    (if vote
      (map-set proposals { proposal-id: proposal-id }
        (merge proposal { yes-votes: (+ (get yes-votes proposal) u1) }))
      (map-set proposals { proposal-id: proposal-id }
        (merge proposal { no-votes: (+ (get no-votes proposal) u1) }))
    )
    (ok true)
  )
)

;; Finalize a proposal after the voting window has closed
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal   (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (playlist   (unwrap! (map-get? playlists { playlist-id: (get playlist-id proposal) }) ERR-PLAYLIST-NOT-FOUND))
      (yes-v      (get yes-votes proposal))
      (no-v       (get no-votes  proposal))
      (total      (+ yes-v no-v))
      (window-end (+ (get created-at proposal) PROPOSAL-DURATION))
    )
    (asserts! (not (get finalized proposal)) ERR-ALREADY-FINALIZED)
    ;; Voting window must have elapsed
    (asserts! (>= stacks-block-height window-end) ERR-STALE-PROPOSAL)
    (let
      (
        ;; Proposal passes when yes-votes / total >= MIN-APPROVAL-BPS / 10000
        (passed (and
                  (> total u0)
                  (>= (* yes-v u10000) (* total MIN-APPROVAL-BPS))))
      )
      (map-set proposals { proposal-id: proposal-id }
        (merge proposal { finalized: true, passed: passed }))
      (if passed
        (execute-proposal-action proposal playlist)
        (ok true)
      )
    )
  )
)

;; Internal: execute the governance action once a proposal passes
(define-private (execute-proposal-action
    (proposal {
      playlist-id: uint, proposer: principal, action: (string-ascii 16),
      track-id: uint, yes-votes: uint, no-votes: uint,
      created-at: uint, finalized: bool, passed: bool
    })
    (playlist {
      owner: principal, title: (string-ascii 128), description: (string-ascii 256),
      created-at: uint, locked: bool, member-count: uint
    }))
  (let
    (
      (pid    (get playlist-id proposal))
      (tid    (get track-id    proposal))
      (action (get action      proposal))
    )
    (if (is-eq action "lock")
      (begin
        (map-set playlists { playlist-id: pid } (merge playlist { locked: true }))
        (ok true)
      )
      (if (is-eq action "unlock")
        (begin
          (map-set playlists { playlist-id: pid } (merge playlist { locked: false }))
          (ok true)
        )
        (if (is-eq action "add-track")
          (let
            (
              (track  (unwrap! (map-get? tracks { track-id: tid }) ERR-TRACK-NOT-FOUND))
              (q-size (get-queue-size pid))
            )
            (asserts! (get active track)   ERR-TRACK-NOT-FOUND)
            (asserts! (< q-size MAX-QUEUE-SIZE) ERR-QUEUE-FULL)
            (asserts!
              (is-none (map-get? playlist-track-index { playlist-id: pid, track-id: tid }))
              ERR-ALREADY-IN-QUEUE)
            (map-set playlist-queue
              { playlist-id: pid, position: q-size }
              { track-id: tid, added-by: (get proposer proposal), added-at: stacks-block-height }
            )
            (map-set playlist-track-index
              { playlist-id: pid, track-id: tid }
              { position: q-size }
            )
            (map-set queue-track-score
              { playlist-id: pid, track-id: tid }
              { score: 0 }
            )
            (set-queue-size pid (+ q-size u1))
            (ok true)
          )
          ;; action == "remove-track"
          (let
            (
              (idx-entry (unwrap! (map-get? playlist-track-index { playlist-id: pid, track-id: tid }) ERR-NOT-IN-QUEUE))
              (position  (get position idx-entry))
              (q-size    (get-queue-size pid))
              (entry     (unwrap! (map-get? playlist-queue { playlist-id: pid, position: position }) ERR-NOT-IN-QUEUE))
            )
            (let ((last-pos (- q-size u1)))
              (if (is-eq position last-pos)
                (map-delete playlist-queue { playlist-id: pid, position: position })
                (let ((last-entry (unwrap! (map-get? playlist-queue { playlist-id: pid, position: last-pos }) ERR-NOT-IN-QUEUE)))
                  (map-set playlist-queue
                    { playlist-id: pid, position: position }
                    last-entry
                  )
                  (map-set playlist-track-index
                    { playlist-id: pid, track-id: (get track-id last-entry) }
                    { position: position }
                  )
                  (map-delete playlist-queue { playlist-id: pid, position: last-pos })
                )
              )
            )
            (map-delete playlist-track-index { playlist-id: pid, track-id: tid })
            (map-delete queue-track-score    { playlist-id: pid, track-id: tid })
            (set-queue-size pid (- q-size u1))
            (ok true)
          )
        )
      )
    )
  )
)

;; ============================================================
;; ADMIN FUNCTIONS (CONTRACT OWNER ONLY)
;; ============================================================

;; Force-deactivate any track (e.g. DMCA takedown)
(define-public (admin-deactivate-track (track-id uint))
  (let ((track (unwrap! (map-get? tracks { track-id: track-id }) ERR-TRACK-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set tracks { track-id: track-id } (merge track { active: false }))
    (ok true)
  )
)

;; Force-unlock any playlist (emergency override)
(define-public (admin-unlock-playlist (playlist-id uint))
  (let ((playlist (unwrap! (map-get? playlists { playlist-id: playlist-id }) ERR-PLAYLIST-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set playlists { playlist-id: playlist-id } (merge playlist { locked: false }))
    (ok true)
  )
)
