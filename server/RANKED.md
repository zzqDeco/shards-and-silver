# Ranked play · pre-release

Sign in, register or recover an account at the tavern door. Sign out from the pause menu. Players sign in before entering the hall, including for practice and LAN. Only Ranked requires a server-verified identity for matchmaking. A ranked game needs four players.

## Game tokens

| Event | Default | Server flag |
| --- | --- | --- |
| First registration | 10 once | `-welcome-tokens` |
| Claim from the keeper | 30 per day | `-daily-tokens` |
| New benefit day | 04:00 UTC+8 | `-reset-hour` |
| Ranked entry | 5 per seat | `-ranked-cost` |

These integers are game balances. There is no cash value, blockchain, shop, transfer or cash payout. The server owns the clock and admission price. A changed quote requires confirmation again. Waiting, local practice, casual matches and Table II LAN matches (both Crest and four-player Riichi East) are free.

Admission deducts all four entries together. A failed admission leaves balances untouched. At the default price the full pool is 20 tokens. The server divides it by placement. A player absent at a normal finish retains their score until the disconnect allowance expires.

| Eligible at settlement | First | Second | Third | Fourth |
| --- | ---: | ---: | ---: | ---: |
| 4 | 10 | 6 | 4 | 0 |
| 3 | 10 | 6 | 4 | |
| 2 | 12 | 8 | | |
| 1 | 20 | | | |

Tied players share the sum of their places. The match number rotates the extra whole tokens within the tied group. With four tied players each wins 5, and ratings and placement progress stay unchanged. A different admission price scales the shares to the actual pool. Prize postings, standings and the receipt commit together once.

If nobody is connected at expiry, or an interrupted service cannot complete settlement, each original entry is refunded once. These cancellations have no ratings or placement result. Startup recovers unclosed entries at their original prices.

## Account and recovery

A stable random player ID links balances and standings. The login name is a separate case-insensitive handle. Use 3–32 ASCII letters, digits, hyphens or underscores and a unique password of 15–128 characters. The service uses a random salt and PBKDF2-HMAC-SHA256 with 600,000 iterations. It limits concurrent verification and attempts per minute. The 12-hour play session stays in memory. Service restarts end these sessions.

Save the single-use recovery code privately. A successful recovery retains the ID, balance, daily eligibility and ratings, rotates the code and invalidates all previous sessions. Sign-out revokes that device. There is no email service or administrator bypass. Losing both password and recovery code can leave the account inaccessible. The account service does not receive Teamie passwords or cookies.

### Remembered devices

When moving the **same account service** from the shared HTTPS port to
the dedicated game port, build both Apple clients with
`SHARDS_ONLINE_URL=wss://game.example.org:9445/shards/v1/play` and
`SHARDS_PREVIOUS_ONLINE_URL=wss://game.example.org/shards/v1/play`.
Substitute the actual host and verify ownership and TLS before distributing.
Leave the second setting empty for unrelated services. Only the same host
on the signed 443 → 9445 route can move an old grant. An existing grant at
the destination wins. Runtime endpoint overrides cannot select another origin
for migration. Accounts without a saved grant still need to sign in.

Sign in once on each Mac or iPhone after upgrading the service and client. A successful sign-in creates a random 32-byte device token. Registration and recovery wait for confirmation of the recovery code before saving the device token. The app never saves your password or recovery code.

* **Local storage.** The game uses a private Application Support folder per app and a separate file per server. The folder uses mode `0700` and the file uses `0600`. Both are marked for exclusion from backup. iPhone also requests complete file protection. The file holds a bearer token without application-level encryption. Processes running under the same Mac user may read it. Sign out on shared machines.
* **Startup.** The server verifies the token before opening the door. A temporary outage keeps the file and triggers retries after 2, 4 and 8 seconds. You can also retry manually or switch accounts. A rejected token returns you to sign-in. A file write failure or older service allows play for this run and shows a warning.
* **Lifetime.** A device grant lasts 90 days. The server extends it on use at most once a day. Each account holds up to eight grants. A ninth displaces the earliest issued or renewed grant. Sign-out removes the local token and requests revocation on the server. If offline, the game reports that the server could not confirm revocation. Account recovery revokes all previous grants and play sessions.
* **Protocol.** Updated Apple clients send `X-Shards-Remember: 1` on password-based requests. Only they receive a `device` field. To restore, send the device bearer in the authorization header of the existing HTTPS login route with an empty JSON object. The reply contains a fresh play session and any active seat. Only the play session authenticates WebSockets. An explicit identity rejection before admission can trigger one renewal and retry of the original request. Accepted moves are never replayed.
* **Upgrades.** Roll out the server first. Forward the remember header and authorization on account routes without logging either credentials or bodies. No new route is required. Snapshot version 3 stores optional device digests and expiration times. A pre-upgrade reader can drop these fields on its next write, forcing a new sign-in. Keep backups private. Restoring an older backup may also reinstate revoked grants.

## Play and progression

The confirmation at Table I shows placement progress or rank, balance and entry price. All four seats join a single skill queue. The server draws the game after forming a group. Crest has two layouts and Riichi East has one tavern table. Casual selections have no effect on this draw. [The catalog](../docs/table-games.md) limits ranked play to approved official entries.

* **Crest.** The referee runs Zig rules with Jolt at 120 Hz, sends 20 snapshots per second and scores three rounds by total silver.
* **Riichi East.** The server keeps the wall private, validates calls and discards, and ranks the four final signed point totals. A receipt retains the exact points. For comparisons each score is the number of strictly lower totals. Ties therefore retain equal places. The two games share the rating, entry price and prize schedule. Casual and LAN results do not affect them.

Four-seat rating parameters are provisional for local play. The design draws on [Glicko](https://www.glicko.net/glicko/glicko.pdf) and [Riot's explanation of MMR and LP](https://support-leagueoflegends.riotgames.com/hc/en-us/articles/4405781372051-MMR-Rank-and-LP).

* Hidden MMR starts at 1500 with uncertainty RD 200. Each valid match is one rating period. A higher total than a rival earns 1, a tie 0.5, a loss 0. Average all three comparisons, each contributing one third of the Glicko information. Calculate all changes from pre-match ratings. RD cannot fall below 50. Each complete idle day adds 225 to its variance, capped at RD 200. Inactivity alone leaves MMR and LP unchanged.
* Match the oldest compatible group of four across all eligible tables, preferring the narrowest spread around the oldest eligible player. Each player's allowable gap starts at 100 MMR, widens by 50 every 15 seconds and stops at 350. Both players in every pair must accept the gap.
* First five valid games update MMR immediately. Game five assigns cumulative LP equal to rounded 1.5 × (MMR − RD/2 − 1100), floored at zero. Each 100 LP advances one division. Bronze, Silver, Gold, Platinum and Diamond each run III, II, I. Crown begins at 1500. Crossing down uses the same thresholds, retaining any remainder.
* Afterwards the change is 48 × (actual − expected) plus a catch-up term, rounded once at the end. The term is (target − LP) / 25 capped at ±10. Target is 1.5 × (pre-game MMR − 1100), floored at zero. A solo first gains 6–40, second and third move within ±12, last loses 6–40. Tied first gains 0–24, tied last loses 0–24. LP never goes negative. A four-way tie is recorded with no rating or placement change.
* After seating, Ranked has no leave action until results. Each seat has 120 seconds of cumulative disconnected time per match. The client retries the original match, map and seat, including after a cold start. A match that finishes before expiry includes the absent player at their earned score.
* In Crest, shots in motion, scoring and other players’ turns continue. When the missing seat must aim, it gets five seconds to resume. After that the referee spends that shot without moving the crest. Returning players keep their unused time. Connected players have 120 seconds to report ready and 120 seconds to aim. An accepted release survives disconnection.
* In Riichi, discard turns allow 20 seconds, calls allow ten seconds and a hand recap lasts three seconds. An absent player has at most five seconds on their own pending decision, within its original deadline. The server passes an unanswered call or discards the drawn tile, choosing a legal discard after a call. The other seats may respond immediately.
* On timeout only seats whose own time ran out forfeit and receive zero tokens. Everyone else ranks by completed rounds or hands. Before the first hand finishes, everyone starts at 25,000 points. If nobody is connected or all four seats forfeit, the referee cancels and refunds the game without a rating change.
* Replaying an identical result returns its receipt. Conflicting scores or forfeits are rejected. The ledger keeps settled receipts across restarts. After settlement the table is free immediately. For 120 seconds a non-forfeiting player can request a replay of their receipt and the final board by match ID. This short replay cache ends on restart. Clients requesting `X-Shards-Results: 2` receive the forfeiting seats and their own award. Older clients can read ordinary finishes but cannot show timeout results.

### Slow connections

Each ranked seat has a 32-packet queue. The referee skips ordinary snapshots for that seat when four slots remain, leaving room for pause, resume, the receipt and the final board. Each snapshot contains the full board. Other seats continue receiving updates. If a write times out or control packets cannot fit, the affected connection closes and the usual 120-second reconnection window applies to the unfinished game. Rejoining uses the original entry hold. Queue pressure alone never cancels a match.

## Reproduce in isolation

Use a cached Go 1.24+ toolchain and game dependencies. These checks spawn temporary loopback services, a native Apple transport probe and independent game workers. They never need real player credentials.

```sh
server/referee.sh macosx
clang++ -std=c++17 -fobjc-arc -Ibuild/macosx -framework Foundation -framework AppKit tests/player.mm -o build/player-probe
cd server
export SHARDS_REFEREE="$PWD/../build/macosx/shards-referee"
export SHARDS_PLAYER_PROBE="$PWD/../build/player-probe"
export SHARDS_SERVICE="$PWD/../build/isolated-service"
go build -buildvcs=false -o "$SHARDS_SERVICE" .
go vet ./...
go test -race -count=1 -timeout=180s ./...
```

With the native probe configured, `TestProcessLedger` starts separate client processes, stops the service, checks an offline launch, restarts the same address and verifies sign-out. The separate four-window replay uses synthetic identities and a temporary account provider. It verifies game presentation only. It does not establish that login is deployed.

## Private storage and backups

The service writes portable version 3 backups and can roll the live season over to version 4. It also reads historical ratings and version 1 and 2 snapshots without redistributing old results. Historical three-seat receipts and refunds apply only to their original players. Retain a separate pre-upgrade backup. Earlier services cannot read version 3. After new activity, preserve the current ledger and use a compatible reader to avoid losing subsequent results.

One process holds an exclusive directory lock. A snapshot contains player password verifiers, recovery code hashes, device token hashes and expiry times, balances, a journal, seat charges, placement progress, MMR and results. The service writes a private file, syncs it, atomically publishes it and syncs the parent directory before acknowledging. A storage failure closes admissions and changes the health check to 503. A missing or damaged player file blocks startup. The checksum detects accidental corruption and does not encrypt data. Use private storage and protect every backup like the live database.

The commands below describe the candidate only. Use absolute paths in approved directories. Run initialization once for a new directory.

The legacy `-accounts-socket` option requires a separate ratings directory. Only zero-fee offers can enter a ranked game in this mode. The external authority must validate the four confirmed offers together and reject any price change. The interface provides no refund or prize transaction. Existing external sessions can reconnect over the ranked WebSocket with their match ID. The authority handles sign-in and session restoration. The local account and device endpoints require `-players`.

```sh
/shards-relay -season-dir /data -state init
/shards-relay -players -season-dir /data -referee /shards-referee -listen :17861
/shards-relay -season-dir /data -state backup -snapshot /backup/unique.snapshot
/shards-relay -season-dir /empty -state restore -snapshot /backup/unique.snapshot
```

Backup reads one committed manifest and verifies its referenced pages and the independent output file. Creation and restore refuse to overwrite an existing file. Validate restores in a separate private directory. A restored older snapshot loses later transactions and can re-enable old password verifiers. Reconcile every intervening posting and account reset before using restored data. Never overwrite live state during a routing rollback.

At 1,024 postings the next write seals the journal prefix in a private, immutable `journal-<sha256>.json` file alongside `standings.json`. Each subsequent full page is published and synced before the version 4 manifest. The manifest contains the ordered hashes and at most 1,023 recent postings. Startup and backup reconcile the entire history. Normal updates still serialize current wallets, ratings, admissions and receipts, so monitor snapshot size and latency.

**Upgrade and rollback** — Keep the whole season directory together. Never copy just the live manifest or remove pages while the service or a backup might be using them. A crash can leave an unreferenced page, which a retry verifies before reuse. Run the matching relay's `-state backup` to produce one self-contained version 3 snapshot. Before going back to a compatible version 3 binary, drain all writers and restore that latest snapshot into a new empty directory. Older readers cannot open the version 4 manifest directly.

## Gateway routing and rollback

For new deployments and cutovers, prefer the merged [dedicated game gateway](../deploy/README.md) in `deploy/`, which isolates `gate` (non-root `65532:65532`, `stream_close_delay 3h5m`), `ranked`, and `relay` on TCP 9445 with a private internal network and automated TLS reload checks. When renewing with Certbot, copy regular files into `$CERT_DIR` (or mount the real archive directory) instead of bind-mounting dangling `live/` symlinks.

If you are instead integrating the ranked and account routes into an existing shared reverse proxy:

1. Back up and validate the active proxy configuration. Recheck existing routes, active sockets, storage and memory. Prepare a private host directory writable only by the candidate UID, plus a protected backup destination. Keep the container root read-only and the port private. Use the existing bridge, a distinct container name and independent resource limits. Start with one worker at a time.
2. Initialize the new player store once. Start a candidate from the verified Linux bundle. Test with disposable data on a different mount, then start the clean store. Check health, identity, refunds, CPU, memory, restart and recovery before routing users.
3. Keep the current `GET /shards/v1/play` casual upstream and its authorization stripping unchanged. Add only WebSocket `GET /shards/v1/ranked` and HTTPS `POST /shards/v1/account/{register,login,recover,logout}` to the candidate on the same origin. Forward game authorization on these routes only. Strip cookies and proxy credentials. Suppress request bodies, tokens and recovery data in logs. Keep `/healthz` internal. Set `stream_close_delay 3h5m` on WebSocket upstreams so reloads do not cut off active matches.
4. Check the entire proxy configuration. Drain active matches first and choose a quiet window for the reload because existing WebSockets may close. Verify Teamie reconnection, casual play, signed-in play, daily claims and a full ranked match.
5. On failure, close new admissions, drain or cancel the candidate, take a verified snapshot and revert just the two new route groups. Validate, reload and recheck the original services. Stop the isolated candidate. Keep its data and backups for reconciliation.
