# ForkSignal

Upgrade-proposal consensus, hard-fork coordination, and network-change ratification on the Stacks blockchain.

## Overview

ForkSignal is a Clarity smart contract that enables stakeholders to collaboratively govern blockchain network upgrades. It provides a structured, on-chain mechanism for creating upgrade proposals, signaling support for hard forks, and ratifying network changes through weighted voting with quorum and super-majority thresholds.

The contract is designed for scenarios where a defined set of registered voters (e.g., node operators, core contributors, or token-weighted delegates) must reach consensus before a network change is enacted.

## Features

- **Proposal lifecycle management** -- Create, activate, finalize, or cancel proposals with well-defined status transitions (Draft, Active, Ratified, Rejected, Cancelled).
- **Weighted voting** -- Each registered voter is assigned a signaling weight, allowing influence to be proportional to stake or responsibility.
- **Quorum enforcement** -- Proposals require at least 50% of registered voters to participate before results are valid.
- **Super-majority approval** -- A 66% weighted super-majority is required for ratification, preventing contentious changes from passing on slim margins.
- **Fork cooldown** -- A mandatory cooldown period of approximately 30 days (4,320 blocks) between ratified forks prevents governance fatigue and rapid destabilizing changes.
- **Configurable voting windows** -- Voting periods range from approximately 1 day (144 blocks) to 140 days (20,160 blocks).
- **Target activation block** -- Each proposal specifies a future block height for activation, giving node operators time to prepare.
- **Proposal cancellation** -- Proposers or the governance admin can cancel active proposals before voting concludes.

## Governance Parameters

| Parameter | Value | Description |
|---|---|---|
| `MIN_VOTING_PERIOD` | 144 blocks | Minimum voting window (~1 day) |
| `MAX_VOTING_PERIOD` | 20,160 blocks | Maximum voting window (~140 days) |
| `QUORUM_THRESHOLD` | 500 (50.0%) | Minimum voter participation rate (basis points out of 1,000) |
| `APPROVAL_THRESHOLD` | 660 (66.0%) | Weighted super-majority required for ratification |
| `FORK_COOLDOWN_PERIOD` | 4,320 blocks | Minimum gap between ratified forks (~30 days) |

## Proposal Status Codes

| Code | Constant | Meaning |
|---|---|---|
| `u0` | `STATUS_DRAFT` | Proposal created but not yet active |
| `u1` | `STATUS_ACTIVE` | Proposal is open for voting |
| `u2` | `STATUS_RATIFIED` | Proposal passed quorum and super-majority |
| `u3` | `STATUS_REJECTED` | Proposal failed quorum or super-majority |
| `u4` | `STATUS_CANCELLED` | Proposal was cancelled by proposer or admin |

## Error Codes

| Code | Constant | Meaning |
|---|---|---|
| `u1000` | `ERR_UNAUTHORIZED` | Caller lacks permission for this action |
| `u1001` | `ERR_NOT_FOUND` | Proposal or voter record does not exist |
| `u1002` | `ERR_ALREADY_VOTED` | Caller has already voted on this proposal |
| `u1003` | `ERR_PROPOSAL_NOT_ACTIVE` | Proposal is not in active status |
| `u1004` | `ERR_VOTING_ENDED` | Voting window has closed |
| `u1005` | `ERR_VOTING_NOT_ENDED` | Voting window has not yet closed |
| `u1006` | `ERR_ALREADY_FINALIZED` | Proposal has already been finalized or cancelled |
| `u1007` | `ERR_INVALID_PARAMS` | Invalid input parameters |
| `u1008` | `ERR_COOLDOWN_ACTIVE` | Fork cooldown period has not elapsed |

## Contract Functions

### Public Functions

#### `register-voter`

```
(register-voter (voter principal) (weight uint)) -> (response bool uint)
```

Registers a new voter or updates an existing voter's weight. Only callable by the contract owner. The weight must be greater than zero. The total registered voter count is incremented only for new registrations.

**Parameters:**
- `voter` -- The principal address of the voter to register.
- `weight` -- The signaling weight assigned to this voter.

---

#### `remove-voter`

```
(remove-voter (voter principal)) -> (response bool uint)
```

Removes a registered voter from the voter registry. Only callable by the contract owner. Decrements the total registered voter count.

**Parameters:**
- `voter` -- The principal address of the voter to remove.

---

#### `create-proposal`

```
(create-proposal
    (title (string-ascii 80))
    (description (string-ascii 256))
    (proposal-type (string-ascii 20))
    (voting-duration uint)
    (target-block uint)) -> (response uint uint)
```

Creates a new proposal and sets it to active status immediately. Only registered voters may create proposals. The voting duration must fall within the allowed range, the target activation block must be after the voting period ends, and the fork cooldown period must have elapsed since the last ratified proposal.

**Parameters:**
- `title` -- Short title for the proposal (max 80 ASCII characters).
- `description` -- Detailed description of the proposed change (max 256 ASCII characters).
- `proposal-type` -- Category of proposal: `"upgrade"`, `"hard-fork"`, or `"parameter"`.
- `voting-duration` -- Length of the voting window in blocks (min 144, max 20,160).
- `target-block` -- The block height at which the change would activate if ratified.

**Returns:** The new proposal ID.

---

#### `vote`

```
(vote (proposal-id uint) (support bool)) -> (response bool uint)
```

Casts a weighted vote on an active proposal. The caller must be a registered voter, the proposal must be active, the voting window must still be open, and the caller must not have already voted on this proposal. Each vote is final and cannot be changed.

**Parameters:**
- `proposal-id` -- The ID of the proposal to vote on.
- `support` -- `true` to vote in favor, `false` to vote against.

---

#### `finalize-proposal`

```
(finalize-proposal (proposal-id uint)) -> (response uint uint)
```

Finalizes a proposal after its voting window has closed. Checks whether quorum was met (at least 50% of registered voters participated) and whether the super-majority threshold was reached (at least 66% of weighted votes in favor). Sets the proposal status to either Ratified or Rejected. If ratified, records the current block height for cooldown enforcement. Can be called by anyone.

**Parameters:**
- `proposal-id` -- The ID of the proposal to finalize.

**Returns:** The new status code (`u2` for ratified, `u3` for rejected).

---

#### `cancel-proposal`

```
(cancel-proposal (proposal-id uint)) -> (response bool uint)
```

Cancels an active proposal. Only the original proposer or the contract owner may cancel. The proposal must still be in active status.

**Parameters:**
- `proposal-id` -- The ID of the proposal to cancel.

---

### Read-Only Functions

#### `get-proposal`

```
(get-proposal (proposal-id uint)) -> (optional { ... })
```

Returns the full proposal record including title, description, type, proposer, block range, status, vote tallies, total voters, and target activation block. Returns `none` if the proposal does not exist.

---

#### `get-vote`

```
(get-vote (proposal-id uint) (voter principal)) -> (optional { support: bool, weight: uint })
```

Returns a specific voter's ballot on a given proposal, including their vote direction and weight. Returns `none` if no vote was cast.

---

#### `get-proposal-count`

```
(get-proposal-count) -> uint
```

Returns the current number of proposals that have been created.

---

#### `get-voter-info`

```
(get-voter-info (voter principal)) -> (optional { weight: uint, registered-at: uint })
```

Returns the registration details for a voter, including their weight and the block height at which they were registered. Returns `none` if the voter is not registered.

---

#### `get-total-voters`

```
(get-total-voters) -> uint
```

Returns the total number of currently registered voters.

---

#### `is-ratified`

```
(is-ratified (proposal-id uint)) -> bool
```

Returns `true` if the given proposal has been ratified, `false` otherwise (including if the proposal does not exist).

---

#### `get-last-ratified-block`

```
(get-last-ratified-block) -> uint
```

Returns the block height at which the most recent proposal was ratified. Used for cooldown calculations. Returns `u0` if no proposal has been ratified.

---

#### `has-voted`

```
(has-voted (proposal-id uint) (voter principal)) -> bool
```

Returns `true` if the given voter has already cast a vote on the specified proposal.

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Stacks CLI](https://docs.stacks.co/) (for mainnet/testnet deployment)

### Setup

1. Install Clarinet if you have not already:

```bash
brew install clarinet
```

Or follow the [Clarinet installation guide](https://github.com/hirosystems/clarinet#installation) for your platform.

2. Create a new Clarinet project:

```bash
clarinet new fork-signal
cd fork-signal
```

3. Add the contract to your project. Place the Clarity source file at:

```
contracts/fork-signal.clar
```

4. Register the contract in `Clarinet.toml` under `[contracts]`:

```toml
[contracts.fork-signal]
path = "contracts/fork-signal.clar"
clarity_version = 2
epoch = 2.5
```

## Testing

### Interactive Console

Launch the Clarinet console for interactive testing:

```bash
clarinet console
```

Example session:

```clarity
;; Register a voter
(contract-call? .fork-signal register-voter 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM u100)

;; Create a proposal
(contract-call? .fork-signal create-proposal
    "Stacks 3.0 Upgrade"
    "Upgrade the network consensus rules to Stacks 3.0"
    "hard-fork"
    u1000
    u50000)

;; Vote in favor
(contract-call? .fork-signal vote u1 true)

;; Check proposal details
(contract-call? .fork-signal get-proposal u1)
```

### Unit Tests

Write tests in the `tests/` directory using Clarinet's testing framework. Run all tests with:

```bash
clarinet test
```

### Contract Analysis

Run static analysis to check for common issues:

```bash
clarinet check
```

## Deployment

### Testnet Deployment

1. Configure your testnet account in `settings/Testnet.toml` with a funded STX address.

2. Generate a deployment plan:

```bash
clarinet deployments generate --testnet
```

3. Review the generated plan in `deployments/default.testnet-plan.yaml`, then apply it:

```bash
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Configure your mainnet account in `settings/Mainnet.toml`.

2. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

Carefully review all transaction costs and contract parameters before confirming the mainnet deployment. The `CONTRACT_OWNER` is permanently set to the deploying address at contract initialization.

## Architecture

```
Voter Registration (admin)
        |
        v
  Proposal Creation (any registered voter)
        |
        v
  Voting Period (144 - 20,160 blocks)
        |
        v
  Finalization (anyone, after voting ends)
       / \
      /   \
     v     v
Ratified  Rejected
     |
     v
Cooldown (4,320 blocks before next ratification)
```

### Data Model

- **proposals** -- Maps proposal IDs to their full record (title, description, type, vote tallies, status, block range, target block).
- **votes** -- Maps (proposal-id, voter) pairs to individual ballots (support direction and weight).
- **registered-voters** -- Maps principal addresses to voter metadata (weight and registration block).

## Security Considerations

- **Admin centralization**: Voter registration and removal are restricted to the contract deployer. Consider transitioning to a DAO-based admin model for production use.
- **Immutable votes**: Once cast, votes cannot be changed or retracted. Voters should signal carefully.
- **Weight manipulation**: The admin could register voters with disproportionate weights. Transparent weight assignment policies should be established off-chain.
- **No vote delegation**: The contract does not support vote delegation or proxy voting. Each registered principal must vote directly.

## License

This project is provided as-is. See the project repository for licensing details.