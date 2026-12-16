# Demo

How the screenshots in the README were made, and what they show.

## The runs

One small task, run in Pi, OpenCode and oh-my-pi: a ten-line cart module whose
discount is subtracted as an amount instead of applied as a fraction, with a test
that fails. The agent is asked to run the tests, find the cause, fix it and run
them again. OpenCode got a longer prompt that also asks for a test of a 100%
discount.

Nine sessions, on six models:

| Model | Agent | Where it ran | Cost shown |
|---|---|---|---|
| `gpt-6.1-terra` | oh-my-pi | OpenAI | $0.03 |
| `gpt-6-luna` | oh-my-pi | OpenAI | <$0.01 |
| `gpt-oss:20b` | Pi, OpenCode | local (Ollama) | <$0.01 |
| `gemma4:26b` | Pi, OpenCode | local (Ollama) | `-` |
| `qwen4:35b-a3b` | Pi | local (Ollama) | `-` |
| `qwen3.6:35b` | Pi, OpenCode | local (Ollama) | `-` |

The local runs never left the machine. The two OpenAI sessions went to OpenAI as
usual; the viewer only recorded them locally.

## Screenshots

Sessions grouped by model. The group header shows each model's share of spend,
session count, cost and tokens.

![Sessions grouped by model: gpt-6.1-terra, gpt-6-luna, gemma4:26b, gpt-oss:20b, qwen4:35b-a3b and qwen3.6:35b](img/sessions.png)

An oh-my-pi session on `gpt-6.1-terra`: every tool call with its arguments and
result, a failed `pytest` call, and the "worth a look" shortcuts. oh-my-pi shows
up as agent `pi` (see Limits in the README).

![An oh-my-pi session on gpt-6.1-terra](img/session-omp-terra.png)

A Pi session on `qwen3.6:35b`, where the agent hit several failed tool calls
(`pytest` was not installed) before it found a way to run the tests.

![A Pi session on qwen3.6:35b](img/session-pi.png)

An OpenCode session on `gemma4:26b`.

![An OpenCode session on gemma4:26b](img/session-opencode.png)

Analytics across all nine sessions: tokens and cost over time, per-model cost,
heaviest sessions.

![Analytics: cost over time, workspaces, models and heaviest sessions](img/analytics.png)

## Reading the cost

Cost is an estimate from public per-token prices. A local model has no real
price, but the viewer matches some names to a public one: `gpt-oss:20b` shows a
few cents here, while `gemma4:26b`, `qwen3.6:35b` and `qwen4:35b-a3b` show `-`.
Read the cost of a local model as what it would cost, not what you paid.

## How to repeat it

Run the install on a scratch home so your own agent configs and session store stay
untouched, then point each agent at a local model:

```sh
export HOME=/tmp/demo-home
./install.sh --host pi,opencode
agent-viewer run pi -p --model ollama/qwen3.6:35b "Run the tests, find why one fails, fix it, and run them again."
agent-viewer run opencode run --model ollama/qwen3.6:35b "Run the tests, explain why one fails, fix it, and run them again."
agent-viewer open
```

Pi needs the model listed in `~/.pi/agent/models.json` under an `ollama`
provider (`baseUrl` `http://localhost:11434/v1`), and OpenCode needs it in
`opencode.json` under an `@ai-sdk/openai-compatible` provider with the same URL.
The oh-my-pi runs used `agent-viewer run omp` with an OpenAI model and the
profile's own login.
