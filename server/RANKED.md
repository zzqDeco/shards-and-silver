# Ranked play · pre-release

Sign in, register or recover an account at the tavern door. Sign out from the pause menu. Players sign in before entering the hall, including for practice and LAN. Only Ranked requires a server-verified identity for matchmaking. A ranked game needs four players.

## Game tokens

| Event | Default | Server flag |
| --- | --- | --- |
| First registration | 10 once | `-welcome-tokens` |
| Claim from the keeper | 30 per day | `-daily-tokens` |
| New benefit day | 04:00 UTC+8 | `-reset-hour` |
| Ranked entry | 5 per seat | `-ranked-cost` |

These integers are game balances. There is no cash value, blockchain, shop, transfer or payout. The server owns the clock and admission price. A changed quote requires confirmation again. Waiting, local practice, casual matches and LAN matches are free.

All four holds commit together after matchmaking. A failed admission leaves every balance untouched. After disconnection the hold remains until the player returns or the table times out. A cancellation, failed game, expired table or four-way tie returns each original hold once. A valid result consumes the holds in the same commit as all four updated ratings and match receipt. Partial ties count. At startup any remaining incomplete tables are refunded at the original prices.

## Account and recovery

A stable random player ID links balances and standings. The login name is a separate case-insensitive handle. Use 3–32 ASCII letters, digits, hyphens or underscores and a unique password of 15–128 characters. The service uses a random salt and PBKDF2-HMAC-SHA256 with 600,000 iterations. It limits concurrent verification and attempts per minute. The Apple client keeps a session in memory for at most 12 hours. Sign in again after restarting the client or service. Session secrets are excluded from snapshots.

Save the single-use recovery code privately. A successful recovery retains the ID, balance, daily eligibility and ratings, rotates the code and invalidates all previous sessions. Sign-out revokes that session. There is no email service or administrator bypass. Losing both password and recovery code can leave the account inaccessible. The account service does not receive Teamie passwords or cookies.

## Play and progression

Table I shows the selected map, placement progress or rank, balance and quoted entry amount. Confirm to queue. Practice is local. Once seated, the referee rebuilds the board and accepts only turn inputs from the assigned seat. The server runs the same Zig rules and 120 Hz Jolt physics as the game, sends 20 snapshots per second and scores three rounds. The result uses total silver, with ties sharing a place. Casual and LAN matches never enter these standings.

Four-seat rating parameters are provisional for local play. The design draws on [Glicko](https://www.glicko.net/glicko/glicko.pdf) and [Riot's explanation of MMR and LP](https://support-leagueoflegends.riotgames.com/hc/en-us/articles/4405781372051-MMR-Rank-and-LP).

* Hidden MMR starts at 1500 with uncertainty RD 200. Each valid match is one rating period. A higher total than a rival earns 1, a tie 0.5, a loss 0. Average all three comparisons, each contributing one third of the Glicko information. Calculate all changes from pre-match ratings. RD cannot fall below 50. Each complete idle day adds 225 to its variance, capped at RD 200. Inactivity alone leaves MMR and LP unchanged.
* Match the oldest compatible group of four on one layout, preferring the narrowest spread around the oldest eligible player. Each player's allowable gap starts at 100 MMR, widens by 50 every 15 seconds and stops at 350. Both players in every pair must accept the gap.
* First five valid games update MMR immediately. Game five assigns cumulative LP equal to rounded 1.5 × (MMR − RD/2 − 1100), floored at zero. Each 100 LP advances one division. Bronze, Silver, Gold, Platinum and Diamond each run III, II, I. Crown begins at 1500. Crossing down uses the same thresholds, retaining any remainder.
* Afterwards the change is 48 × (actual − expected) plus a catch-up term, rounded once at the end. The term is (target − LP) / 25 capped at ±10. Target is 1.5 × (pre-game MMR − 1100), floored at zero. A solo first gains 6–40, second and third move within ±12, last loses 6–40. Tied first gains 0–24, tied last loses 0–24. LP never goes negative. A four-way tie is recorded with no rating or placement change.
* A disconnect pauses play for up to 60 seconds from the first missing seat. Only the original verified account can reclaim its missing seat in that match and layout. Expired or interrupted games award nothing. The last result can be retrieved while the table is retained. Repeating a match ID with the same result returns the original receipt. Conflicting results fail. A service restart preserves settled standings and receipts. It ends live matches.

### Slow connections

Each ranked seat has a 32-packet queue. The referee skips ordinary snapshots for that seat when four slots remain, leaving room for pause, resume, the receipt and the final board. Each snapshot contains the full board. Other seats continue receiving updates. If a write times out or control packets cannot fit, the affected connection closes and the usual 60-second reconnection window applies to the unfinished game. Rejoining uses the original entry hold. Queue pressure alone never cancels a match.

## Reproduce in isolation

Use a cached Go 1.24+ toolchain and game dependencies. These checks spawn temporary loopback services, a native Apple transport probe and independent game workers. They never need real player credentials.

```sh
server/referee.sh macosx
clang++ -std=c++17 -fobjc-arc -framework Foundation -framework AppKit tests/player.mm -o build/player-probe
cd server
export SHARDS_REFEREE="$PWD/../build/macosx/shards-referee"
export SHARDS_PLAYER_PROBE="$PWD/../build/player-probe"
export SHARDS_SERVICE="$PWD/../build/isolated-service"
go build -buildvcs=false -o "$SHARDS_SERVICE" .
go vet ./...
go test -race -count=1 -timeout=180s ./...
```

The separate four-window replay uses synthetic identities and a temporary account provider. It verifies game presentation only. It does not establish that login is deployed.

## Private storage and backups

The four-seat service reads old three-seat snapshots and writes version 2. Historical results and refunds apply only to the three original players. Older binaries cannot read version 2. Keep the corresponding original snapshot separately when testing an upgrade.

One process holds an exclusive directory lock. A snapshot contains player password verifiers, recovery code hashes, balances, a journal, seat charges, placement progress, MMR and results. The service writes a private file, syncs it, atomically publishes it and syncs the parent directory before acknowledging. A storage failure closes admissions and changes the health check to 503. A missing or damaged player file blocks startup. The checksum detects accidental corruption and does not encrypt data. Use private storage and protect every backup like the live database.

The commands below describe the candidate only. Use absolute paths in approved directories. Run initialization once for a new directory. The old external authority option remains separate and cannot use a player store.

```sh
/shards-relay -season-dir /data -state init
/shards-relay -players -season-dir /data -referee /shards-referee -listen :17861
/shards-relay -season-dir /data -state backup -snapshot /backup/unique.snapshot
/shards-relay -season-dir /empty -state restore -snapshot /backup/unique.snapshot
```

Backup reads one committed inode and verifies the copy. Creation and restore refuse to overwrite an existing file. Validate restores in a separate private directory. A restored older snapshot loses later transactions and can re-enable old password verifiers. Reconcile every intervening posting and account reset before using restored data. Never overwrite live state during a routing rollback. The single-writer JSON snapshot rewrites the full journal per commit. Limit the pilot to one ranked table and monitor size and write latency before expanding.

## Candidate routing and rollback · pending approval

1. Back up and validate the active proxy configuration. Recheck existing routes, active sockets, storage and memory. Prepare a private host directory writable only by the candidate UID, plus a protected backup destination. Keep the container root read-only and the port private. Use the existing bridge, a distinct container name and independent resource limits. Start with one worker at a time.
2. Initialize the new player store once. Start a candidate from the verified Linux bundle. Test with disposable data on a different mount, then start the clean store. Check health, identity, refunds, CPU, memory, restart and recovery before routing users.
3. Keep the current `GET /shards/v1/play` casual upstream and its authorization stripping unchanged. Add only WebSocket `GET /shards/v1/ranked` and HTTPS `POST /shards/v1/account/{register,login,recover,logout}` to the candidate on the same origin. Forward game authorization on these routes only. Strip cookies and proxy credentials. Suppress request bodies, tokens and recovery data in logs. Keep `/healthz` internal.
4. Check the entire proxy configuration. Drain active matches first and choose a quiet window for the reload because existing WebSockets may close. Verify Teamie reconnection, casual play, signed-in play, daily claims and a full ranked match.
5. On failure, close new admissions, drain or cancel the candidate, take a verified snapshot and revert just the two new route groups. Validate, reload and recheck the original services. Stop the isolated candidate. Keep its data and backups for reconciliation.
