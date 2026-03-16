# WaveFork

WaveFork is a fan-governed playlist engine deployed on the Stacks blockchain. It allows communities to collaboratively build and curate music playlists through on-chain voting, track submissions, and a governance system that enforces member consensus before mutating locked playlists.

Tracks live in a global catalogue where anyone can submit and vote. Playlists are collaborative spaces — members curate ordered queues, rank tracks inside them, and, when the playlist is locked, must pass governance proposals to make any changes.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Error Codes](#error-codes)
- [Constants](#constants)
- [Contract Functions](#contract-functions)
  - [Read-Only Functions](#read-only-functions)
  - [Track Management](#track-management)
  - [Playlist Management](#playlist-management)
  - [Queue Management](#queue-management)
  - [Governance](#governance)
  - [Admin Functions](#admin-functions)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [License](#license)

---

## Features

- **Global Track Catalogue** — Any principal can submit a track with a title, URI (IPFS or URL), and genre. Duplicate URIs are rejected.
- **Community Voting** — Users upvote or downvote tracks in the global catalogue. Each principal may cast exactly one vote per track.
- **Collaborative Playlists** — Playlist owners invite members who can collaboratively enqueue and dequeue tracks in an ordered queue (up to 50 tracks).
- **In-Queue Ranking** — Members vote on individual tracks within a playlist queue, producing per-track scores that clients can use to surface the most popular entries.
- **Playlist Locking** — Owners can lock a playlist, preventing direct mutations. All changes to a locked playlist must go through a governance proposal.
- **On-Chain Governance** — Members create proposals to add tracks, remove tracks, lock, or unlock a playlist. Proposals are open for a configurable voting window (~7 days). A proposal passes when yes-votes reach at least 51% of total votes cast.
- **Ownership Transfers** — Playlist ownership can be transferred to any existing member.
- **Admin Safety Valves** — The contract owner can force-deactivate tracks (e.g., DMCA compliance) and force-unlock any playlist in an emergency.

---

## Architecture Overview

```
Global Catalogue
  tracks                  -- all submitted tracks
  track-uri-index         -- prevents duplicate URIs
  track-votes             -- one vote per (track, voter)

Playlists
  playlists               -- playlist metadata + lock state
  playlist-members        -- membership per playlist
  playlist-queue-size     -- current queue length per playlist
  playlist-queue          -- ordered queue entries (position -> track)
  playlist-track-index    -- reverse lookup: is a track in a playlist?
  queue-votes             -- one vote per (playlist, track, voter)
  queue-track-score       -- aggregate score per track in a queue

Governance
  proposals               -- proposal metadata + vote tallies
  proposal-votes          -- one vote per (proposal, voter)
```

---

## Error Codes

| Constant | Code | Meaning |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller lacks permission for this action |
| `ERR-TRACK-NOT-FOUND` | `u101` | Track does not exist or is inactive |
| `ERR-PLAYLIST-NOT-FOUND` | `u102` | Playlist does not exist |
| `ERR-ALREADY-VOTED` | `u103` | Caller has already voted on this item |
| `ERR-INVALID-PARAMS` | `u104` | A required parameter is empty or invalid |
| `ERR-QUEUE-FULL` | `u105` | Playlist queue has reached the 50-track limit |
| `ERR-ALREADY-IN-QUEUE` | `u106` | Track is already present in this playlist queue |
| `ERR-NOT-IN-QUEUE` | `u107` | Track is not present in this playlist queue |
| `ERR-PLAYLIST-LOCKED` | `u108` | Playlist is locked; use governance to mutate it |
| `ERR-TRACK-EXISTS` | `u109` | A track with this URI already exists |
| `ERR-NOT-MEMBER` | `u110` | Caller is not a member of this playlist |
| `ERR-ALREADY-MEMBER` | `u111` | Principal is already a member of this playlist |
| `ERR-STALE-PROPOSAL` | `u112` | Voting window has closed or has not yet closed (context-dependent) |
| `ERR-PROPOSAL-NOT-FOUND` | `u113` | Proposal does not exist |
| `ERR-ALREADY-FINALIZED` | `u114` | Proposal has already been finalized |
| `ERR-BELOW-THRESHOLD` | `u115` | Reserved for future threshold checks |

---

## Constants

| Constant | Value | Description |
|---|---|---|
| `CONTRACT-OWNER` | deployer | The principal that deployed the contract |
| `MAX-QUEUE-SIZE` | `50` | Maximum number of tracks allowed in a single playlist queue |
| `PROPOSAL-DURATION` | `1008` blocks | Voting window for governance proposals (~7 days at ~10 min/block) |
| `MIN-APPROVAL-BPS` | `5100` | Minimum approval in basis points (51%) required for a proposal to pass |

---

## Contract Functions

### Read-Only Functions

---

#### `get-track`

```clarity
(get-track (track-id uint))
```

Returns the full track record for the given `track-id`, or `none` if it does not exist.

**Returns:** `(optional { submitter, title, uri, genre, upvotes, downvotes, submitted-at, active })`

---

#### `get-playlist`

```clarity
(get-playlist (playlist-id uint))
```

Returns the playlist metadata for the given `playlist-id`, or `none` if it does not exist.

**Returns:** `(optional { owner, title, description, created-at, locked, member-count })`

---

#### `get-queue-entry`

```clarity
(get-queue-entry (playlist-id uint) (position uint))
```

Returns the queue entry at the given position within a playlist, or `none` if no entry exists at that position.

**Parameters:**
- `playlist-id` — ID of the target playlist
- `position` — Zero-based index in the queue

**Returns:** `(optional { track-id, added-by, added-at })`

---

#### `get-playlist-queue-length`

```clarity
(get-playlist-queue-length (playlist-id uint))
```

Returns the current number of tracks in the playlist queue.

**Returns:** `uint`

---

#### `get-track-vote`

```clarity
(get-track-vote (track-id uint) (voter principal))
```

Returns the global catalogue vote record for the given voter and track, or `none` if no vote has been cast.

**Returns:** `(optional { vote: int })` where `1` is an upvote and `-1` is a downvote.

---

#### `get-queue-vote`

```clarity
(get-queue-vote (playlist-id uint) (track-id uint) (voter principal))
```

Returns the in-queue vote record for the given voter, playlist, and track.

**Returns:** `(optional { vote: int })`

---

#### `get-queue-track-score`

```clarity
(get-queue-track-score (playlist-id uint) (track-id uint))
```

Returns the aggregate score for a track within a specific playlist queue. Defaults to `{ score: 0 }` if no votes have been recorded.

**Returns:** `{ score: int }`

---

#### `get-proposal`

```clarity
(get-proposal (proposal-id uint))
```

Returns the full proposal record, or `none` if it does not exist.

**Returns:** `(optional { playlist-id, proposer, action, track-id, yes-votes, no-votes, created-at, finalized, passed })`

---

#### `is-member`

```clarity
(is-member (playlist-id uint) (user principal))
```

Returns `true` if `user` is a member of the given playlist, `false` otherwise.

**Returns:** `bool`

---

#### `track-in-playlist`

```clarity
(track-in-playlist (playlist-id uint) (track-id uint))
```

Returns `true` if the track is currently present in the playlist queue.

**Returns:** `bool`

---

#### `get-track-net-score`

```clarity
(get-track-net-score (track-id uint))
```

Returns the net score of a track in the global catalogue (`upvotes - downvotes`).

**Returns:** `(response int uint)` — `(ok int)` on success, `ERR-TRACK-NOT-FOUND` if the track does not exist.

---

#### `get-current-block`

```clarity
(get-current-block)
```

Returns the current Stacks block height. Useful for computing proposal deadlines off-chain.

**Returns:** `uint`

---

### Track Management

---

#### `submit-track`

```clarity
(submit-track (title (string-ascii 128)) (uri (string-ascii 256)) (genre (string-ascii 32)))
```

Submits a new track to the global catalogue. The caller becomes the submitter.

**Parameters:**
- `title` — Human-readable track title (1–128 characters)
- `uri` — IPFS CID or URL pointing to audio metadata (1–256 characters); must be unique
- `genre` — Genre label (up to 32 characters)

**Returns:** `(ok uint)` containing the new `track-id`.

**Errors:** `ERR-INVALID-PARAMS` if title or URI is empty; `ERR-TRACK-EXISTS` if URI is already registered.

---

#### `upvote-track`

```clarity
(upvote-track (track-id uint))
```

Casts an upvote for a track in the global catalogue. Each principal may vote once per track.

**Parameters:**
- `track-id` — ID of the track to upvote

**Returns:** `(ok true)`

**Errors:** `ERR-TRACK-NOT-FOUND` if the track is inactive or missing; `ERR-ALREADY-VOTED` if the caller has already voted.

---

#### `downvote-track`

```clarity
(downvote-track (track-id uint))
```

Casts a downvote for a track in the global catalogue. Each principal may vote once per track.

**Parameters:**
- `track-id` — ID of the track to downvote

**Returns:** `(ok true)`

**Errors:** `ERR-TRACK-NOT-FOUND` if the track is inactive or missing; `ERR-ALREADY-VOTED` if the caller has already voted.

---

#### `deactivate-track`

```clarity
(deactivate-track (track-id uint))
```

Marks a track as inactive, removing it from consideration for new queue additions. Only the original submitter or the contract owner may call this.

**Parameters:**
- `track-id` — ID of the track to deactivate

**Returns:** `(ok true)`

**Errors:** `ERR-TRACK-NOT-FOUND`; `ERR-NOT-AUTHORIZED` if caller is neither the submitter nor the contract owner.

---

### Playlist Management

---

#### `create-playlist`

```clarity
(create-playlist (title (string-ascii 128)) (description (string-ascii 256)))
```

Creates a new playlist. The caller is set as owner and is automatically added as the first member.

**Parameters:**
- `title` — Playlist title (1–128 characters)
- `description` — Short description (up to 256 characters)

**Returns:** `(ok uint)` containing the new `playlist-id`.

**Errors:** `ERR-INVALID-PARAMS` if the title is empty.

---

#### `add-member`

```clarity
(add-member (playlist-id uint) (new-member principal))
```

Adds a new collaborator to the playlist. Only the playlist owner may call this.

**Parameters:**
- `playlist-id` — ID of the playlist
- `new-member` — Principal to add as a collaborator

**Returns:** `(ok true)`

**Errors:** `ERR-PLAYLIST-NOT-FOUND`; `ERR-NOT-AUTHORIZED` if caller is not the owner; `ERR-ALREADY-MEMBER` if the principal is already a member.

---

#### `leave-playlist`

```clarity
(leave-playlist (playlist-id uint))
```

Allows a member to voluntarily remove themselves from a playlist. The owner cannot leave; they must transfer ownership first.

**Parameters:**
- `playlist-id` — ID of the playlist to leave

**Returns:** `(ok true)`

**Errors:** `ERR-PLAYLIST-NOT-FOUND`; `ERR-NOT-MEMBER` if the caller is not a member; `ERR-NOT-AUTHORIZED` if the caller is the owner.

---

#### `transfer-ownership`

```clarity
(transfer-ownership (playlist-id uint) (new-owner principal))
```

Transfers playlist ownership to another existing member. Only the current owner may call this.

**Parameters:**
- `playlist-id` — ID of the playlist
- `new-owner` — Principal of the member receiving ownership

**Returns:** `(ok true)`

**Errors:** `ERR-PLAYLIST-NOT-FOUND`; `ERR-NOT-AUTHORIZED` if caller is not the owner; `ERR-NOT-MEMBER` if `new-owner` is not already a member.

---

#### `lock-playlist`

```clarity
(lock-playlist (playlist-id uint))
```

Locks the playlist so that all future mutations (add track, remove track, unlock) must go through a governance proposal. Only the playlist owner may call this directly.

**Parameters:**
- `playlist-id` — ID of the playlist to lock

**Returns:** `(ok true)`

**Errors:** `ERR-PLAYLIST-NOT-FOUND`; `ERR-NOT-AUTHORIZED` if caller is not the owner.

---

### Queue Management

---

#### `enqueue-track`

```clarity
(enqueue-track (playlist-id uint) (track-id uint))
```

Appends an active track to the end of an unlocked playlist queue. Only playlist members may call this.

**Parameters:**
- `playlist-id` — ID of the target playlist
- `track-id` — ID of the track to add

**Returns:** `(ok uint)` containing the zero-based position at which the track was inserted.

**Errors:** `ERR-PLAYLIST-NOT-FOUND`; `ERR-TRACK-NOT-FOUND` if the track is inactive or missing; `ERR-NOT-MEMBER`; `ERR-PLAYLIST-LOCKED`; `ERR-QUEUE-FULL` if the queue is at 50 tracks; `ERR-ALREADY-IN-QUEUE`.

---

#### `dequeue-track`

```clarity
(dequeue-track (playlist-id uint) (track-id uint))
```

Removes a track from an unlocked playlist queue. The caller must be the principal who added the track, the playlist owner, or the contract owner. The queue is kept compact by swapping the last entry into the vacated slot.

**Parameters:**
- `playlist-id` — ID of the target playlist
- `track-id` — ID of the track to remove

**Returns:** `(ok true)`

**Errors:** `ERR-PLAYLIST-NOT-FOUND`; `ERR-NOT-IN-QUEUE`; `ERR-PLAYLIST-LOCKED`; `ERR-NOT-AUTHORIZED`.

---

#### `upvote-queue-track`

```clarity
(upvote-queue-track (playlist-id uint) (track-id uint))
```

Casts an upvote on a track within a specific playlist queue, incrementing its in-queue score. Each member may vote once per track per playlist.

**Parameters:**
- `playlist-id` — ID of the playlist
- `track-id` — ID of the track to upvote

**Returns:** `(ok true)`

**Errors:** `ERR-NOT-MEMBER`; `ERR-NOT-IN-QUEUE`; `ERR-ALREADY-VOTED`.

---

#### `downvote-queue-track`

```clarity
(downvote-queue-track (playlist-id uint) (track-id uint))
```

Casts a downvote on a track within a specific playlist queue, decrementing its in-queue score. Each member may vote once per track per playlist.

**Parameters:**
- `playlist-id` — ID of the playlist
- `track-id` — ID of the track to downvote

**Returns:** `(ok true)`

**Errors:** `ERR-NOT-MEMBER`; `ERR-NOT-IN-QUEUE`; `ERR-ALREADY-VOTED`.

---

### Governance

---

#### `create-proposal`

```clarity
(create-proposal (playlist-id uint) (action (string-ascii 16)) (track-id uint))
```

Creates a governance proposal to mutate a playlist. The proposer must be a playlist member and automatically casts a yes vote. Proposals are required for any changes to locked playlists but can also be used for unlocked ones.

**Parameters:**
- `playlist-id` — ID of the target playlist
- `action` — One of `"add-track"`, `"remove-track"`, `"lock"`, `"unlock"`
- `track-id` — ID of the relevant track; pass `u0` when the action is `"lock"` or `"unlock"`

**Returns:** `(ok uint)` containing the new `proposal-id`.

**Errors:** `ERR-PLAYLIST-NOT-FOUND`; `ERR-NOT-MEMBER`; `ERR-INVALID-PARAMS` if the action string is not one of the four valid values; `ERR-TRACK-NOT-FOUND` if a track action references a non-existent track.

---

#### `vote-on-proposal`

```clarity
(vote-on-proposal (proposal-id uint) (vote bool))
```

Casts a yes (`true`) or no (`false`) vote on an open proposal. The proposal must still be within its voting window and must not have been finalized.

**Parameters:**
- `proposal-id` — ID of the proposal to vote on
- `vote` — `true` for yes, `false` for no

**Returns:** `(ok true)`

**Errors:** `ERR-PROPOSAL-NOT-FOUND`; `ERR-ALREADY-FINALIZED`; `ERR-STALE-PROPOSAL` if the voting window has closed; `ERR-NOT-MEMBER`; `ERR-ALREADY-VOTED`.

---

#### `finalize-proposal`

```clarity
(finalize-proposal (proposal-id uint))
```

Finalizes a proposal after its voting window has elapsed. Anyone may call this. If the yes-vote ratio meets or exceeds `MIN-APPROVAL-BPS` (51%), the proposal is marked as passed and its action is executed immediately.

**Supported actions executed on pass:**
- `"lock"` — Sets the playlist `locked` field to `true`
- `"unlock"` — Sets the playlist `locked` field to `false`
- `"add-track"` — Appends the specified track to the playlist queue
- `"remove-track"` — Removes the specified track from the playlist queue

**Parameters:**
- `proposal-id` — ID of the proposal to finalize

**Returns:** `(ok true)`

**Errors:** `ERR-PROPOSAL-NOT-FOUND`; `ERR-ALREADY-FINALIZED`; `ERR-STALE-PROPOSAL` if the voting window has not yet closed; forwarded errors from queue mutation if the action fails (e.g., `ERR-QUEUE-FULL`, `ERR-ALREADY-IN-QUEUE`).

---

### Admin Functions

These functions are callable only by `CONTRACT-OWNER`.

---

#### `admin-deactivate-track`

```clarity
(admin-deactivate-track (track-id uint))
```

Force-deactivates a track. Intended for compliance actions such as DMCA takedowns.

**Parameters:**
- `track-id` — ID of the track to deactivate

**Returns:** `(ok true)`

**Errors:** `ERR-TRACK-NOT-FOUND`; `ERR-NOT-AUTHORIZED`.

---

#### `admin-unlock-playlist`

```clarity
(admin-unlock-playlist (playlist-id uint))
```

Force-unlocks a playlist regardless of its governance state. Intended as an emergency override.

**Parameters:**
- `playlist-id` — ID of the playlist to unlock

**Returns:** `(ok true)`

**Errors:** `ERR-PLAYLIST-NOT-FOUND`; `ERR-NOT-AUTHORIZED`.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18+ (optional, for off-chain tooling)
- [Git](https://git-scm.com/)

### Clone and Set Up

```bash
git clone https://github.com/your-org/wavefork.git
cd wavefork
clarinet check
```

`clarinet check` will typecheck all Clarity contracts and report any syntax or type errors.

### Project Structure

```
wavefork/
  contracts/
    wavefork.clar        # Main contract
  tests/
    wavefork_test.ts     # Clarinet test suite
  Clarinet.toml          # Project manifest
  settings/
    Devnet.toml          # Local devnet configuration
    Testnet.toml         # Testnet deployment configuration
    Mainnet.toml         # Mainnet deployment configuration
```

---

## Running Tests

```bash
clarinet test
```

To run tests with verbose output:

```bash
clarinet test --reporter verbose
```

To open the interactive Clarinet console and call functions manually:

```bash
clarinet console
```

Example console session:

```clarity
;; Submit a track
(contract-call? .wavefork submit-track "My Track" "ipfs://Qm..." "electronic")

;; Create a playlist
(contract-call? .wavefork create-playlist "My Playlist" "A collaborative queue")

;; Enqueue the track (track-id 1, playlist-id 1)
(contract-call? .wavefork enqueue-track u1 u1)

;; Upvote the track in the queue
(contract-call? .wavefork upvote-queue-track u1 u1)

;; Check the queue score
(contract-call? .wavefork get-queue-track-score u1 u1)
```

---

## Deployment

### Deploy to Devnet (Local)

Start a local Stacks devnet:

```bash
clarinet integrate
```

This spins up a local Bitcoin node, Stacks node, and the Stacks API. The contract is deployed automatically to the devnet address configured in `Clarinet.toml`.

### Deploy to Testnet

1. Ensure `settings/Testnet.toml` contains your deployer address.
2. Fund the deployer address with testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).
3. Deploy:

```bash
clarinet deployments apply --testnet
```

4. Confirm deployment on the [Stacks Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet).

### Deploy to Mainnet

1. Ensure `settings/Mainnet.toml` contains your deployer address.
2. Confirm the deployer wallet holds sufficient STX to cover transaction fees.
3. Deploy:

```bash
clarinet deployments apply --mainnet
```

4. Confirm deployment on the [Stacks Explorer](https://explorer.hiro.so/).

### Post-Deployment Verification

After deployment, verify the contract is live by calling a read-only function:

```bash
# Using the Stacks CLI
stacks-cli call-read-only-contract \
  --contract-address <DEPLOYER_ADDRESS> \
  --contract-name wavefork \
  --function-name get-current-block \
  --network mainnet
```

---

## License

MIT License. See [LICENSE](LICENSE) for details.