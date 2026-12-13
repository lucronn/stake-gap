# Stake Gap · Quote replay

[Open the calculator](https://lucronn.github.io/stake-gap/) · [Watch the 65-second replay](https://lucronn.github.io/stake-gap/demo.html)

Built with Codex during the hackathon. Codex assisted with the replay UI, capture scripts and checks.

Open index.html in the extracted folder. Select JitoSOL, then choose the one-token quoted output from the saved Jupiter quotes. Switch to its minimum at 10 basis points. The first gives the swap a 3,389-lamport lead. The second gives the stake claim a 1,311,835-lamport lead. Extra costs start at zero. Editing a holding clears the quote. Editing a quote clears the saved label.

## December 13, 2026 sample

The calculator verified 12 of 25 pools, with eight above $1,000 daily volume. At finalized Solana slot 481038697 it used pool supply, backing and stake withdrawal fees. Seven of the eight CoinGecko marks were below gross backing and all seven remained below net backing. Three mints failed the combined supply or precision check and ten prices were unavailable or stale.

From 14:18:45 through 14:19:14 UTC, Jupiter returned 24 exact-input quotes for 1, 100 and 1,000 tokens per eligible mint. Substituting quoted output for the CoinGecko estimate changed four comparisons. All three GTSOL sizes switched from swap to stake. One JitoSOL switched from stake to swap. At the quoted 10 bp minimum, stake led in every case.

The observations are sequential. The price, pool and quote slots can differ. The minimum is the threshold in Jupiter’s response. Execution could fail, and selling yields liquid SOL while withdrawing produces delegated stake. Check validator availability, minimum amounts, cooldown and actual network costs separately. The sample assumes a single withdrawal.

## Reproduce

- Run `zsh replay.zsh` to regenerate comparison.csv and archive.js from quotes.json using Python 3.11+. The raw responses contain the request URLs, venue routes, quote slots and an embedded copy of the matching pool snapshot.
- Run `zsh verify.zsh` with Playwright for Python and its Chromium, WebKit and Firefox browsers installed. It checks the displayed results against the independent integer calculations and tests stale snapshot handling.
- For a new capture, work in a copy. Run `zsh capture.zsh` and then `zsh replay.zsh`. A partial capture cannot pass the complete grid check. A changed snapshot hides the old picker and download. Run verification before sharing a new data set.

## How CoinGecko API is used

The December 13 build matches [CoinGecko](https://www.coingecko.com/en/api) Solana platform addresses to the mints in the [Sanctum registry](https://github.com/igneous-labs/sanctum-lst-list). The public simple/price endpoint supplies the SOL price for each token, its update time, rolling USD volume and the SOL/USD conversion. These marks drive the chart and the initial sale estimate. Missing marks and marks more than 15 minutes old at collection are excluded. A saved [Jupiter](https://dev.jup.ag/docs/swap/get-quote) quote replaces the calculator’s sale estimate for a particular size.

## How Solana is used

One finalized getMultipleAccounts call reads each pool and mint together. The reader checks program ownership, mint identity, decimals, supply and epoch. It decodes the stake withdrawal fee from the pool account. Following the [SPL Stake Pool calculation](https://github.com/solana-program/stake-pool/blob/main/program/src/state.rs), the app rounds the fee up in token units and stake down in lamports. Changing the withdrawal cost or swap cost adjusts the break-even amount without changing the quote.

## Setup and screenshots

The bundled app runs locally with no build step or wallet. To refresh using a different public Solana node, export SOLANA_RPC in the shell before running the capture. The .env.example file shows the default. The scripts use exported values directly. The node must accept 50 accounts in one request. The replay and quote selection were developed on December 13 during the hackathon.

![Desktop comparison and saved JitoSOL minimum](chromium.png)

![Mobile calculator](webkit.png)
