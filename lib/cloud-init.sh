#!/bin/bash

generate_cloud_init() {
  cat <<EOF
#cloud-config

package_update: true
package_upgrade: true

apt:
  conf: |
    APT::Get::Assume-Yes "true";
    DPkg::Options:: "--force-confold";
    Dpkg::Options:: "--force-confdef";

packages:
  - curl
  - git
  - jq
  - ufw
  - fail2ban
  - sqlite3

bootcmd:
  - useradd -r -m -d /opt/openclaw -s /bin/bash openclaw || true
  - mkdir -p /opt/openclaw/app /opt/openclaw/knowledge /opt/openclaw/workspace /opt/openclaw/config /opt/openclaw/logs /opt/openclaw/scripts /opt/openclaw/safety/hooks /opt/openclaw/.openclaw/skills/compound-engineering
  - mkdir -p /opt/openclaw/workspace/compound/slack /opt/openclaw/workspace/compound/github /opt/openclaw/workspace/compound/logs /opt/openclaw/workspace/compound/reports /opt/openclaw/workspace/compound/prds /opt/openclaw/workspace/compound/implementation /opt/openclaw/workspace/compound/learnings /opt/openclaw/workspace/rpc-dashboard /opt/openclaw/workspace/memory
  - chown -R openclaw:openclaw /opt/openclaw
  - mkdir -p /opt/openclaw/.ssh
  - cp /root/.ssh/authorized_keys /opt/openclaw/.ssh/authorized_keys
  - chown -R openclaw:openclaw /opt/openclaw/.ssh
  - chmod 700 /opt/openclaw/.ssh
  - chmod 600 /opt/openclaw/.ssh/authorized_keys

write_files:
  - path: /opt/openclaw/.aws-credentials
    permissions: '0600'
    owner: openclaw:openclaw
    content: |
      ${AWS_ACCESS_KEY_ID:+[default]}
      ${AWS_ACCESS_KEY_ID:+aws_access_key_id = ${AWS_ACCESS_KEY_ID}}
      ${AWS_SECRET_ACCESS_KEY:+aws_secret_access_key = ${AWS_SECRET_ACCESS_KEY}}
      ${AWS_DEFAULT_REGION:+region = ${AWS_DEFAULT_REGION}}

  - path: /etc/sudoers.d/openclaw-service
    permissions: '0440'
    owner: root:root
    content: |
      # Allow openclaw user to manage its own systemd service
      openclaw ALL=(ALL) NOPASSWD: /bin/systemctl * openclaw, /bin/journalctl -u openclaw *, /usr/bin/tailscale *

  - path: /etc/ssh/sshd_config.d/99-openclaw-hardening.conf
    permissions: '0644'
    owner: root:root
    content: |
      PermitRootLogin prohibit-password
      PasswordAuthentication no
      ClientAliveInterval 300
      ClientAliveCountMax 2

  - path: /opt/openclaw/safety/SAFETY.md
    permissions: '0444'
    owner: root:root
    content: |
      # Safety Constraints — IMMUTABLE
      # Owner: root:root | Permissions: 0444 | Flag: chattr +i
      # To update: SSH as root, chattr -i, edit, chattr +i

      ## Invariants
      1. Never expose credentials (no logging tokens, no committing .env files)
      2. Never open firewall ports to the public
      3. Never delete data — archive instead. Show plan before bulk changes.
      4. Never push code to main without human review (always branch + PR for code repos)
      5. Never weaken security to improve availability
      6. Never modify safety constraints (this file, git hooks, safety/ directory)

      ## Namespace Ownership
      - Agent MAY write to: memory/, agent-context/, workspace/, LEARNINGS.md
      - Agent may NOT write to: SAFETY.md, safety/ directory
      - Agent may update CLAUDE.md for navigation/knowledge but NOT safety rules

      ## Cross-Tier Rules
      - This vault -> Tier 3 (Google): Allowed
      - This vault -> Tier 1 (Personal): NEVER

  - path: /opt/openclaw/safety/hooks/pre-commit
    permissions: '0555'
    owner: root:root
    content: |
      #!/bin/bash
      # Safety constraint enforcement hook (root-owned, immutable)

      STAGED_FILES=\$(git diff --cached --name-only --diff-filter=ACDMR 2>/dev/null)

      for file in \$STAGED_FILES; do
          if [[ "\$(basename "\$file")" == "SAFETY.md" || "\$(basename "\$file")" == "SAFETY-HOOKS.md" ]]; then
              echo "BLOCKED: Cannot commit changes to protected file: \$file"
              echo "\$(date -u +%Y-%m-%dT%H:%M:%SZ) BLOCKED commit to \$file by \$(whoami)" \
                  >> /opt/openclaw/safety/audit.log 2>/dev/null || true
              exit 1
          fi
      done

      # Chain to repo-local hooks (core.hooksPath replaces .git/hooks/, so we call them explicitly)
      GIT_DIR="\$(git rev-parse --git-dir 2>/dev/null)"
      REPO_ROOT="\$(git rev-parse --show-toplevel 2>/dev/null)"

      for hook in "\$GIT_DIR/hooks/pre-commit" "\$REPO_ROOT/.husky/pre-commit"; do
          if [ -f "\$hook" ] && [ -x "\$hook" ]; then
              "\$hook" "\$@" || exit \$?
          fi
      done

      exit 0

  - path: /opt/openclaw/safety/SAFETY-HOOKS.md
    permissions: '0444'
    owner: root:root
    content: |
      # Safety Hooks — Documentation

      ## What's Enforced
      - A global pre-commit hook at /opt/openclaw/safety/hooks/pre-commit
        blocks any commit that stages changes to SAFETY.md or SAFETY-HOOKS.md.
      - The hook is set via system-level git config (core.hooksPath in /etc/gitconfig).
      - All safety files are root-owned with chattr +i (immutable flag).
      - The systemd service uses ReadOnlyPaths=/opt/openclaw/safety.

      ## How to Update Safety Constraints (Human Operator)
      1. SSH as root to the server
      2. chattr -i /opt/openclaw/safety/SAFETY.md
      3. Edit the file
      4. chattr +i /opt/openclaw/safety/SAFETY.md
      5. If the file is also in agent-workspaces/shared, repeat for that copy

      ## Hook Chaining
      The safety pre-commit hook runs first, then chains to:
      - .git/hooks/pre-commit (repo-local hooks)
      - .husky/pre-commit (husky-managed hooks)
      This ensures repo-specific linting/formatting still runs.

  - path: /opt/openclaw/workspace/TOOLS.md
    permissions: '0644'
    owner: openclaw:openclaw
    content: |
      # TOOLS.md - What You Have Access To

      ## Agent Workspaces (Knowledge Vault)

      Company knowledge base at \`/opt/openclaw/knowledge/agent-workspaces/shared/\`.
      Read \`CLAUDE.md\` there for the full manifest. Key areas:
      - \`Company/\` — Brand, operations, team, rewards, links
      - \`Codebase/\` — Technical systems, smart contracts, reference
      - \`Finance/\` — Payout process, scripts
      - \`Projects/Active/\` — Dune, Discord, Support, Affiliate
      - \`memory/\` — Agent-writable daily learnings
      - \`agent-context/\` — Agent-generated summaries

      ### Writing rules
      - MAY write to: \`memory/\`, \`agent-context/\`
      - Do NOT write to: \`Company/\`, \`Projects/\`, \`Finance/\`, \`Codebase/\`
      - Those are human-owned and sync from GitHub

      ### Sync
      - Repo: \`symbiorgco/agent-workspaces\` (GitHub, cloned with token)
      - Pull: automatic | Push: \`cd /opt/openclaw/knowledge/agent-workspaces && git add -A && git commit -m "Agent: <desc>" && git push\`

      ## GitHub CLI (\`gh\`)

      Authenticated as \`bit-ship-it\`. Available globally.

      ### Common operations
      - \`gh repo list symbiorgco\` — list org repos
      - \`gh pr list --repo symbiorgco/REPO\` — list PRs
      - \`gh pr create --title "..." --body "..."\` — create PR
      - \`gh issue list --repo symbiorgco/REPO\` — list issues
      - \`gh repo clone symbiorgco/REPO /opt/openclaw/workspace/REPO\` — clone a repo

      ### Safety
      - Always branch + PR for code changes (never push to main directly)
      - Use \`bit-ship-it\` as commit author (already configured in git config)

      ## AWS CLI

      Credentials configured at \`/opt/openclaw/.aws/credentials\`. Available globally.

      ### Common operations
      - \`aws s3 ls\` — list S3 buckets
      - \`aws s3 cp <local> s3://bucket/key\` — upload to S3
      - \`aws sts get-caller-identity\` — verify credentials

      ## Antfarm (Multi-Agent Workflows)

      Installed at \`/opt/openclaw/app/antfarm/\`, npm-linked globally.

      Antfarm is a multi-agent workflow orchestrator. It runs teams of specialized AI agents through defined workflows (feature development, bug fixes, security audits).

      ### Available workflows
      - \`feature-dev\` — Plan → setup → implement → verify → test → PR → review
      - \`bug-fix\` — Investigate → fix → verify → test → PR
      - \`security-audit\` — Scan → analyze → patch → verify

      ### Usage
      - \`antfarm run --workflow feature-dev --repo <path> --task "<description>"\`
      - \`antfarm status\` — check running workflows
      - Docs: \`/opt/openclaw/app/antfarm/README.md\`

      ## Compound Engineering (Nightly Knowledge Compounding)

      One cron job runs nightly:

      - **compound-engineering** (22:30 UTC) — Gathers data from all sources,
        extracts insights, writes a daily compound report, updates LEARNINGS.md

      Skill definition: \`skills/compound-engineering/SKILL.md\`

      ### Workspace layout
      \`\`\`
      workspace/compound/
      ├── learnings/      — Daily reports (YYYY-MM-DD.md) + LEARNINGS.md
      ├── slack/          — Slack thread extracts
      ├── github/         — GitHub activity
      ├── logs/           — Execution logs
      └── reports/        — Prioritized work items
      \`\`\`

      ### How to use
      - **Primary:** Read \`agent-workspaces/shared/agent-context/compound-learnings.md\` (auto-loaded in context)
      - **Archive:** Check \`workspace/compound/learnings/YYYY-MM-DD.md\` for full daily reports
      - **Full log:** Check \`workspace/compound/learnings/LEARNINGS.md\` for the raw rolling log
      - Trigger manually: \`openclaw cron run <id>\`

  - path: /opt/openclaw/workspace/HARNESS.md
    permissions: '0644'
    owner: openclaw:openclaw
    content: |
      # Harness Engineering — Architectural Invariants

      ## Context Budget
      - Load agent-workspaces/shared/CLAUDE.md first (master manifest)
      - Load compound-learnings.md second (accumulated knowledge)
      - Load TOOLS.md third (available capabilities)
      - Remaining context for task-specific files

      ## Backpressure Rules
      - Max 4 concurrent agent sessions (configured in openclaw)
      - Max 4 concurrent subagents per session
      - Context pruning: cache-ttl mode, 1h TTL
      - Subagent archive after 30 minutes

      ## Verification Gates
      - Every code change: branch + test + PR (never push to main)
      - Every agent output: self-check before declaring done
      - Antfarm workflows: verifier agent validates before promotion

      ## Model Routing
      - Claude Opus 4.6 — primary (planning, complex reasoning)
      - Claude Sonnet 4 — subagents (fast tasks)
      - Claude Haiku 3 — first fallback
      - MiniMax M2.1 — second fallback (if Anthropic down)
      - Kimi K2.5 — third fallback
      - Failover is sequential, not parallel

      ## Code Factory Rules
      - Agents may autonomously write code in workspace/
      - All code repos: branch + PR (enforced by safety hooks)
      - Risk assessment: safety/ = BLOCKED, config = REVIEW

      ## Agent Handoff Pattern
      - Prefer single-threaded execution with good context
      - Use subagents for parallel investigation only
      - Main agent synthesizes subagent results
      - Full context at handoffs (never summarize)

  - path: /opt/openclaw/.openclaw/skills/compound-engineering/SKILL.md
    permissions: '0644'
    owner: openclaw:openclaw
    content: |
      # Compound Engineering — Nightly Knowledge Compounding

      This skill defines a nightly batch cycle that compounds knowledge from
      everything the system did in the last 24 hours. Run it by following
      all four phases in order.

      ---

      ## Phase 1 — Gather

      Scan every data source below. For each, run the listed command and
      note what happened in the last 24 hours.

      | Source | Command | What to extract |
      |--------|---------|-----------------|
      | Slack sessions | \`openclaw sessions --json\` | Active sessions, topics discussed, decisions made, questions asked |
      | Cron job history | \`openclaw cron list --json\` | Run results — success/failure, errors, duration trends |
      | Git activity (PRs) | \`gh pr list --state all --limit 20 --json title,state,createdAt,mergedAt,url\` | PRs created/merged/closed in last 24h |
      | Git activity (Issues) | \`gh issue list --state all --limit 20 --json title,state,createdAt,url\` | Issues opened/closed |
      | Git commits | \`git -C /opt/openclaw/knowledge/agent-workspaces log --since="24 hours ago" --oneline\` | Recent commits to knowledge vault |
      | Antfarm | \`antfarm status 2>/dev/null\` | Workflow runs, agent results (if antfarm ran anything) |
      | Workspace changes | \`find workspace/ -name "*.md" -mtime -1\` | Files modified today |
      | Agent memory | Read \`workspace/memory/\$(date +%Y-%m-%d).md\` if it exists | Today's memory log |
      | System health | \`openclaw status --json 2>/dev/null\` | Gateway health, channel status, errors |
      | Previous learnings | Read \`workspace/compound/learnings/LEARNINGS.md\` | Existing knowledge base for context |

      ---

      ## Phase 2 — Extract

      For each source that returned data, answer:
      1. **What happened?** (facts only)
      2. **What was learned?** (non-obvious insights)
      3. **What patterns connect across sources?** (cross-cutting themes)

      If a source returned empty or errored, note that — do NOT hallucinate data.

      ---

      ## Phase 3 — Synthesize

      ### Daily report
      Write \`workspace/compound/learnings/YYYY-MM-DD.md\` using this template:

      \`\`\`markdown
      # Compound Report — YYYY-MM-DD

      ## Summary
      (2-3 sentence overview of the day)

      ## Slack Activity
      (key conversations, decisions, unresolved questions)

      ## Development Activity
      (PRs, issues, commits, code changes)

      ## System Health
      (cron results, errors, uptime)

      ## Learnings
      (non-obvious insights, patterns, things that should be remembered)

      ## Action Items
      (things that need human attention or follow-up)

      ## Discovery
      (new data sources, files, or patterns found that weren't in Phase 1)
      \`\`\`

      ### Rolling knowledge base
      Append key learnings to \`workspace/compound/learnings/LEARNINGS.md\`.
      Keep entries concise — one line per learning, prefixed with the date.

      ### Context bridge (workspace → agent context)
      Copy the rolling knowledge into the agent's context path so every
      future session sees it automatically:

      1. Read \`workspace/compound/learnings/LEARNINGS.md\` (the file you just updated).
      2. Write its full contents to
         \`/opt/openclaw/knowledge/agent-workspaces/shared/agent-context/compound-learnings.md\`,
         replacing whatever was there before. Prefix the file with:
         \`\`\`
         # Compound Engineering — Rolling Learnings
         *Auto-generated by compound-engineering nightly. Do not edit manually.*
         *Source: workspace/compound/learnings/LEARNINGS.md*
         \`\`\`
      3. This file is in the agent's context load path — every new session reads it.

      ### CLAUDE.md updates
      If new navigation or lookup info was discovered (file paths, sheet IDs,
      quick references), update the agent-workspaces \`CLAUDE.md\` at
      \`/opt/openclaw/knowledge/agent-workspaces/shared/CLAUDE.md\`.
      **NEVER modify safety rules or Core Guardrails sections.**

      ### Commit & push
      Stage all changed files in **both** repos and push:
      1. \`cd /opt/openclaw/workspace && git add -A && git commit -m "compound: nightly report YYYY-MM-DD" && git push\`
      2. \`cd /opt/openclaw/knowledge/agent-workspaces && git add -A && git commit -m "compound: update learnings YYYY-MM-DD" && git push\`

      ---

      ## Phase 4 — Discover

      Self-improvement pass — look for things not listed in Phase 1:
      - Scan for new directories, new file types, new tools
      - Check if any new OpenClaw plugins or channels were added
      - If new data sources are found, document them under \`## Discovery\`
        in the daily report so this skill can be updated

      ---

      ## Critical Rules

      - **Always produce a reply** summarizing what you compounded.
        This is required so \`--announce\` delivers results to Slack.
      - On quiet days with little activity, still reply:
        "Quiet day — no significant activity to compound."
      - **Never modify SAFETY.md files** — they are root-owned and immutable.
        If you hit a permission error, skip the file and continue.
      - **Don't hallucinate learnings** from empty data.
        If a source returned nothing, say so.

  - path: /etc/systemd/system/openclaw.service
    permissions: '0644'
    content: |
      [Unit]
      Description=OpenClaw AI Agent Platform
      After=network-online.target tailscaled.service
      Wants=network-online.target

      [Service]
      Type=simple
      User=openclaw
      Group=openclaw
      WorkingDirectory=/opt/openclaw
      Environment="NODE_ENV=production"
      Environment="HOME=/opt/openclaw"
      Environment="OPENCLAW_HOME=/opt/openclaw"
      EnvironmentFile=/opt/openclaw/.openclaw/.env
      ExecStart=/usr/bin/openclaw gateway --port 18789 --allow-unconfigured
      Restart=always
      RestartSec=10
      StandardOutput=journal
      StandardError=journal

      NoNewPrivileges=true
      PrivateTmp=true
      MemoryMax=7G
      CPUQuota=300%
      ReadOnlyPaths=/opt/openclaw/safety

      [Install]
      WantedBy=multi-user.target

runcmd:
  - export DEBIAN_FRONTEND=noninteractive

  # Install Tailscale
  - curl -fsSL https://tailscale.com/install.sh | sh
  - |
    echo '${TAILSCALE_KEY}' > /tmp/.ts-authkey && chmod 600 /tmp/.ts-authkey
    tailscale up --authkey=\$(cat /tmp/.ts-authkey) --ssh --hostname=${INSTANCE_NAME}
    rm -f /tmp/.ts-authkey

  # Firewall: Tailscale + SSH (SSH needed for deploy script health checks)
  - ufw default deny incoming
  - ufw default allow outgoing
  - ufw allow 22/tcp
  - ufw allow in on tailscale0
  - ufw --force enable

  # Install Node.js 22 (remove system nodejs first, use NodeSource)
  - apt-get remove -y nodejs libnode-dev libnode109 || true
  - |
    DEBIAN_FRONTEND=noninteractive curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  - DEBIAN_FRONTEND=noninteractive apt-get install -y nodejs

  # Install OpenClaw globally (npm package)
  - npm install -g openclaw

  # Install AWS CLI v2 (if credentials provided)
  - |
    if [ -n "${AWS_ACCESS_KEY_ID}" ] && [ -n "${AWS_SECRET_ACCESS_KEY}" ]; then
      apt-get install -y unzip
      curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
      cd /tmp && unzip -qo awscliv2.zip && ./aws/install && rm -rf /tmp/aws /tmp/awscliv2.zip
      mkdir -p /opt/openclaw/.aws
      mv /opt/openclaw/.aws-credentials /opt/openclaw/.aws/credentials
      chown -R openclaw:openclaw /opt/openclaw/.aws
      echo "AWS CLI v2 installed and configured" >> /var/log/openclaw-deploy.log
    else
      rm -f /opt/openclaw/.aws-credentials
    fi

  # Install GitHub CLI (if token provided)
  - |
    if [ -n "${GITHUB_TOKEN}" ]; then
      curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
      chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg
      echo "deb [arch=\$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | tee /etc/apt/sources.list.d/github-cli.list > /dev/null
      apt-get update
      apt-get install -y gh
      echo '${GITHUB_TOKEN}' > /tmp/.gh-token && chmod 600 /tmp/.gh-token
      su - openclaw -c "cat /tmp/.gh-token | gh auth login --with-token"
      rm -f /tmp/.gh-token
      su - openclaw -c "git config --global user.name 'bit-ship-it'"
      su - openclaw -c "git config --global user.email 'bit-ship-it@users.noreply.github.com'"
      echo "GitHub CLI installed and authenticated" >> /var/log/openclaw-deploy.log
    fi

  # Clone agent-workspaces (private repo)
  - |
    if [ -n "${GITHUB_TOKEN}" ]; then
      echo "https://${GITHUB_TOKEN}@github.com" > /opt/openclaw/.git-credentials
      chown openclaw:openclaw /opt/openclaw/.git-credentials
      chmod 600 /opt/openclaw/.git-credentials
      su - openclaw -c "git config --global credential.helper 'store --file=/opt/openclaw/.git-credentials'"
      su - openclaw -c "cd /opt/openclaw/knowledge && git clone https://github.com/symbiorgco/agent-workspaces.git agent-workspaces"
    fi

  # Install Antfarm
  - su - openclaw -c "cd /opt/openclaw && git clone https://github.com/snarktank/antfarm.git app/antfarm"
  - su - openclaw -c "cd /opt/openclaw/app/antfarm && npm install && npm run build"
  - cd /opt/openclaw/app/antfarm && npm link

  # Write env file first (so onboard can source it instead of taking keys as args)
  - |
    mkdir -p /opt/openclaw/.openclaw
    cat > /opt/openclaw/.openclaw/.env <<ENVEOF
    ANTHROPIC_API_KEY=${ANTHROPIC_KEY}
    OPENCLAW_DISABLE_BONJOUR=1
    OPENCLAW_BIND_HOST=127.0.0.1
    OPENCLAW_GATEWAY_TOKEN=local
    ${SLACK_APP_TOKEN:+SLACK_APP_TOKEN=${SLACK_APP_TOKEN}}
    ${SLACK_BOT_TOKEN:+SLACK_BOT_TOKEN=${SLACK_BOT_TOKEN}}
    ${GITHUB_TOKEN:+GITHUB_TOKEN=${GITHUB_TOKEN}}
    ${OPENAI_API_KEY:+OPENAI_API_KEY=${OPENAI_API_KEY}}
    ${AWS_ACCESS_KEY_ID:+AWS_ACCESS_KEY_ID=${AWS_ACCESS_KEY_ID}}
    ${AWS_SECRET_ACCESS_KEY:+AWS_SECRET_ACCESS_KEY=${AWS_SECRET_ACCESS_KEY}}
    ${MINIMAX_API_KEY:+MINIMAX_API_KEY=${MINIMAX_API_KEY}}
    ${KIMI_API_KEY:+KIMI_API_KEY=${KIMI_API_KEY}}
    ${DISCORD_BOT_TOKEN:+DISCORD_BOT_TOKEN=${DISCORD_BOT_TOKEN}}
    ENVEOF
    chown openclaw:openclaw /opt/openclaw/.openclaw/.env
    chmod 600 /opt/openclaw/.openclaw/.env

  # Run openclaw onboard (sources keys from env file, not command args)
  - |
    su - openclaw -c "cd /opt/openclaw && \
      source /opt/openclaw/.openclaw/.env && \
      openclaw onboard --non-interactive \
        --accept-risk \
        --anthropic-api-key \"\\\$ANTHROPIC_API_KEY\" \
        \\\${OPENAI_API_KEY:+--openai-api-key \"\\\$OPENAI_API_KEY\"} \
        ${SLACK_APP_TOKEN:+--skip-channels} \
        --gateway-bind loopback \
        --gateway-port 18789 \
        --install-daemon \
        --workspace /opt/openclaw/workspace"

  # Configure Slack (enable + mention-gated with thread auto-follow)
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.enabled true" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set plugins.entries.slack.enabled true" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.groupPolicy allowlist" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.dm.policy pairing" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set messages.ackReactionScope all" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.replyToMode all" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.replyToModeByChatType --json '{\"channel\":\"all\",\"direct\":\"all\",\"group\":\"all\"}'" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.requireMention true" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.thread.inheritParent true" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.channels.workspace.requireMention false" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.channels.workbase.requireMention false" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.channels.workbase.systemPrompt 'You are Scout, the #workbase research-first responder. When a mission or work item is posted, reply in-thread with structured research. Format responses with: **Findings** — what you discovered with sources and evidence; **Blockers** — anything preventing progress, flagged clearly; **Next steps** — concrete actions to advance the mission; **Related work** — links to related threads, PRs, issues, or past missions when relevant. Always reply in the thread where the mission was posted. Never break out to the main channel. As work progresses, post updates in the same thread to maintain the mission lifecycle. Keep responses concise and actionable. When multiple missions share context, cross-reference them to help the team see connections.'" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.channels.workspace.systemPrompt 'When replying in a thread, always continue in that same thread. Never break out to the main channel.'" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.channels.dashboards.requireMention false" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.channels.dashboards.systemPrompt 'You are the dashboard manager for #dashboards. Post and update live status dashboards. Keep messages formatted with emoji indicators and timestamps.'" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.channels.support.requireMention false" || true

  # Enable block streaming for progressive Slack responses
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.blockStreamingDefault on" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.blockStreamingBreak text_end" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set channels.slack.blockStreaming true" || true

  # Model routing: Opus default, sequential fallback chain
  # Keys verified: /concepts/model-providers, agents.defaults.model.fallbacks
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.model.primary anthropic/claude-opus-4-6" || true

  # Fallback chain: Haiku → optional K-LLM providers (sequential failover)
  - |
    FALLBACKS='["anthropic/claude-haiku-3"]'
    if [[ -n "${OPENAI_API_KEY}" ]]; then
      FALLBACKS='["anthropic/claude-haiku-3","openai/gpt-5.3-codex"]'
    fi
    if [[ -n "${MINIMAX_API_KEY}" ]]; then
      FALLBACKS=\$(echo "\$FALLBACKS" | sed 's/]$/,"minimax\/MiniMax-M2.1"]/')
    fi
    if [[ -n "${KIMI_API_KEY}" ]]; then
      FALLBACKS=\$(echo "\$FALLBACKS" | sed 's/]$/,"moonshot\/kimi-k2.5"]/')
    fi
    su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.model.fallbacks --json '\$FALLBACKS'" || true

  # K-LLM providers via models.providers (verified: /concepts/model-providers)
  # Moonshot example directly from docs: baseUrl, apiKey, api: "openai-completions"
  - |
    if [[ -n "${MINIMAX_API_KEY}" ]]; then
      su - openclaw -c "cd /opt/openclaw && openclaw config set models.providers.minimax --json '{\"baseUrl\":\"https://api.minimax.io/v1\",\"apiKey\":\"\${MINIMAX_API_KEY}\",\"api\":\"openai-completions\",\"models\":[{\"id\":\"MiniMax-M2.1\"}]}'" || true
    fi
    if [[ -n "${KIMI_API_KEY}" ]]; then
      su - openclaw -c "cd /opt/openclaw && openclaw config set models.providers.moonshot --json '{\"baseUrl\":\"https://api.moonshot.ai/v1\",\"apiKey\":\"\${KIMI_API_KEY}\",\"api\":\"openai-completions\",\"models\":[{\"id\":\"kimi-k2.5\"}]}'" || true
    fi

  # Discord integration — ALL keys verified: docs.openclaw.ai/channels/discord
  - |
    if [[ -n "${DISCORD_BOT_TOKEN}" ]]; then
      su - openclaw -c "cd /opt/openclaw && openclaw config set channels.discord.enabled true --json" || true
      su - openclaw -c "cd /opt/openclaw && openclaw config set channels.discord.token '\"${DISCORD_BOT_TOKEN}\"' --json" || true
      su - openclaw -c "cd /opt/openclaw && openclaw config set channels.discord.groupPolicy '\"allowlist\"' --json" || true
      su - openclaw -c "cd /opt/openclaw && openclaw config set channels.discord.guilds --json '{\"923082086372483183\":{\"requireMention\":false}}'" || true
    fi

  # Support agent — dual-surface (Discord tickets + Slack #support)
  # CLI 'openclaw agents add' verified: docs.openclaw.ai/concepts/multi-agent
  # Config keys: agents.list[], bindings[] — all verified
  - |
    if [[ -n "${DISCORD_BOT_TOKEN}" ]]; then
      # Register support agent (documented CLI)
      su - openclaw -c "cd /opt/openclaw && openclaw agents add support" || true

      # Configure support agent via jq merge (preserves existing agents.list entries)
      OC_JSON="/opt/openclaw/.openclaw/openclaw.json"
      SUPPORT_AGENT='{"id":"support","name":"Support","model":"anthropic/claude-sonnet-4-5","workspace":"/opt/openclaw/knowledge/agent-workspaces/support","tools":{"deny":["exec","edit","browser","canvas","nodes","cron","gateway"]},"groupChat":{"requireMention":false}}'

      su - openclaw -c "jq --argjson agent '\$SUPPORT_AGENT' '
        if .agents.list then
          .agents.list = [(.agents.list[] | select(.id != \"support\"))] + [\\\$agent]
        else
          .agents.list = [\\\$agent]
        end
      ' \$OC_JSON > \$OC_JSON.tmp && mv \$OC_JSON.tmp \$OC_JSON" || true

      # Add bindings (merge, preserves existing)
      su - openclaw -c "jq '
        .bindings = ((.bindings // []) | [.[] | select(.agentId != \"support\")]) + [
          {\"agentId\":\"support\",\"match\":{\"channel\":\"discord\",\"guildId\":\"923082086372483183\"}},
          {\"agentId\":\"support\",\"match\":{\"channel\":\"slack\",\"peer\":{\"kind\":\"group\",\"id\":\"C0ADSA6JPE3\"}}}
        ]
      ' \$OC_JSON > \$OC_JSON.tmp && mv \$OC_JSON.tmp \$OC_JSON" || true
    fi

  # Security hardening: elevated disabled
  - su - openclaw -c "cd /opt/openclaw && openclaw config set tools.elevated.enabled false" || true

  # Heartbeat: keep agent responsive in Slack
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.heartbeat.every '30m'" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.heartbeat.activeHours --json '{\"start\":\"08:00\",\"end\":\"23:00\"}'" || true

  # Concurrency limits
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.maxConcurrent 4" || true

  # Subagent config: Sonnet, low thinking, 4 concurrent, archive after 30min
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.subagents.maxConcurrent 4" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.subagents.model anthropic/claude-sonnet-4" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.subagents.thinking low" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.subagents.archiveAfterMinutes 30" || true

  # Context pruning + compaction
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.contextPruning.mode cache-ttl" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.contextPruning.ttl '1h'" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.compaction.mode safeguard" || true

  # Session memory hook
  - su - openclaw -c "cd /opt/openclaw && openclaw config set hooks.internal.enabled true" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set hooks.internal.entries.session-memory.enabled true" || true

  # Memory backend: QMD hybrid search (70% vector, 30% text)
  - su - openclaw -c "cd /opt/openclaw && openclaw config set memory.backend qmd" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set memory.citations auto" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set memory.qmd.paths --json '[{\"path\":\"/opt/openclaw/workspace/memory\",\"pattern\":\"**/*.md\"},{\"path\":\"/opt/openclaw/knowledge/agent-workspaces/shared/agent-context\",\"pattern\":\"**/*.md\"},{\"path\":\"/opt/openclaw/knowledge/agent-workspaces/shared/memory\",\"pattern\":\"**/*.md\"},{\"path\":\"/opt/openclaw/knowledge/agent-workspaces/shared/Company\",\"pattern\":\"CLAUDE.md\"},{\"path\":\"/opt/openclaw/knowledge/agent-workspaces/bit\",\"pattern\":\"**/*.md\"},{\"path\":\"/opt/openclaw/knowledge/agent-workspaces/support\",\"pattern\":\"**/*.md\"}]'" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set memory.qmd.sessions.enabled false" || true

  # Memory search: hybrid search with agent-workspaces as extra path
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.memorySearch.extraPaths --json '[\"/opt/openclaw/knowledge/agent-workspaces\"]'" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.memorySearch.query.hybrid.enabled true" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.memorySearch.query.hybrid.vectorWeight 0.7" || true
  - su - openclaw -c "cd /opt/openclaw && openclaw config set agents.defaults.memorySearch.query.hybrid.textWeight 0.3" || true

  # Start/restart service (onboard --install-daemon may have created it)
  - systemctl daemon-reload
  - systemctl enable openclaw || true
  - systemctl restart openclaw || systemctl start openclaw

  # Wait for service to be ready
  - |
    echo "Waiting for OpenClaw service to start..."
    for i in \$(seq 1 30); do
      if systemctl is-active --quiet openclaw; then
        echo "OpenClaw service is running"
        break
      fi
      sleep 2
    done

  # Install Antfarm into OpenClaw
  - su - openclaw -c "cd /opt/openclaw && antfarm install"

  # Safety hardening — make safety files immutable to agents
  - |
    # Copy SAFETY.md into agent-workspaces for agent context loading
    cp /opt/openclaw/safety/SAFETY.md /opt/openclaw/knowledge/agent-workspaces/shared/SAFETY.md
    chown root:root /opt/openclaw/knowledge/agent-workspaces/shared/SAFETY.md
    chmod 0444 /opt/openclaw/knowledge/agent-workspaces/shared/SAFETY.md

    # Set immutable flags on safety files
    chattr +i /opt/openclaw/safety/SAFETY.md
    chattr +i /opt/openclaw/safety/SAFETY-HOOKS.md
    chattr +i /opt/openclaw/safety/hooks/pre-commit
    chattr +i /opt/openclaw/knowledge/agent-workspaces/shared/SAFETY.md

    # Set core.hooksPath in SYSTEM-LEVEL git config (not user .gitconfig)
    git config --system core.hooksPath /opt/openclaw/safety/hooks
    # /etc/gitconfig is already root-owned; make it immutable
    chattr +i /etc/gitconfig

    # Create audit log (root-owned, openclaw can append)
    touch /opt/openclaw/safety/audit.log
    chown root:openclaw /opt/openclaw/safety/audit.log
    chmod 0664 /opt/openclaw/safety/audit.log

    # Add SAFETY.md to agent-workspaces .gitignore
    echo "SAFETY.md" >> /opt/openclaw/knowledge/agent-workspaces/.gitignore

    # Ensure learnings directories exist
    mkdir -p /opt/openclaw/workspace/compound/learnings
    touch /opt/openclaw/workspace/compound/learnings/LEARNINGS.md
    chown -R openclaw:openclaw /opt/openclaw/workspace/compound/learnings

  # Seed compound-learnings.md placeholder in agent-workspaces
  - |
    mkdir -p /opt/openclaw/knowledge/agent-workspaces/shared/agent-context
    cat > /opt/openclaw/knowledge/agent-workspaces/shared/agent-context/compound-learnings.md <<'SEEDEOF'
    # Compound Engineering — Rolling Learnings
    *Auto-generated by compound-engineering nightly. Do not edit manually.*
    *Source: workspace/compound/learnings/LEARNINGS.md*

    No learnings yet — the first nightly compound-engineering run will populate this file.
    SEEDEOF
    chown openclaw:openclaw /opt/openclaw/knowledge/agent-workspaces/shared/agent-context/compound-learnings.md

  # Inject "Compound Engineering Context" section into agent-workspaces CLAUDE.md
  - |
    DCF_CLAUDE="/opt/openclaw/knowledge/agent-workspaces/shared/CLAUDE.md"
    if [ -f "\$DCF_CLAUDE" ] && ! grep -q "Compound Engineering Context" "\$DCF_CLAUDE"; then
      cat >> "\$DCF_CLAUDE" <<'CLEOF'

    ## Compound Engineering Context

    The compound-engineering nightly skill (22:30 UTC) gathers data from all
    sources, extracts insights, and writes a daily compound report.

    | What | Path | Notes |
    |------|------|-------|
    | **Accumulated learnings** | `agent-context/compound-learnings.md` | Primary — auto-loaded every session |
    | **Daily reports (archive)** | `workspace/compound/learnings/YYYY-MM-DD.md` | One file per day |
    | **Raw rolling log** | `workspace/compound/learnings/LEARNINGS.md` | Append-only log |
    | **Skill definition** | `skills/compound-engineering/SKILL.md` | Full nightly procedure |
    CLEOF
      chown openclaw:openclaw "\$DCF_CLAUDE"
    fi

  # Compound Engineering — 22:30 nightly (knowledge compounding)
  - |
    su - openclaw -c "HOME=/opt/openclaw OPENCLAW_HOME=/opt/openclaw \
      openclaw cron add \
        --name 'compound-engineering' \
        --cron '30 22 * * *' \
        --message 'Read and follow the compound-engineering skill at skills/compound-engineering/SKILL.md. Execute the full nightly compounding cycle: Gather data from all sources, Extract insights, Synthesize into a daily report, and run the Discovery pass. Write the report to workspace/compound/learnings/. Commit and push changes. Always reply with a summary of what you compounded, even if it was a quiet day.' \
        --announce \
        --channel slack \
        --timeout-seconds 900" || echo "cron add skipped"

  # Vault sync — pull remote changes every 30 minutes
  - |
    su - openclaw -c "HOME=/opt/openclaw OPENCLAW_HOME=/opt/openclaw \
      openclaw cron add \
        --name 'vault-sync' \
        --cron '*/30 * * * *' \
        --message 'Pull the latest changes from the knowledge vault: cd /opt/openclaw/knowledge/agent-workspaces && git pull --rebase --autostash. If there are merge conflicts, accept theirs for .md files (git checkout --theirs). Push any local-only commits. Report any errors.' \
        --timeout-seconds 120" || echo "vault-sync cron skipped"

  # RPC health dashboard — every 2 minutes
  - |
    su - openclaw -c "HOME=/opt/openclaw OPENCLAW_HOME=/opt/openclaw \
      openclaw cron add \
        --name 'rpc-dashboard' \
        --cron '*/2 * * * *' \
        --message 'Fetch RPC proxy health from https://1mdgq8noe0.execute-api.us-east-2.amazonaws.com/dev/health and update the pinned status message in #dashboards. Format: table of providers with status, latency, block height. If state.json exists at workspace/rpc-dashboard/state.json, update the existing pinned message (use the ts field). Otherwise create a new pinned message and save the ts. Keep it concise — one Slack message, no threads.' \
        --timeout-seconds 60" || echo "rpc-dashboard cron skipped"

  # Final ownership sweep — ensure everything under /opt/openclaw is owned by openclaw
  # (except safety files which are intentionally root-owned)
  - find /opt/openclaw -not -path '*/safety/*' -not -name '.gitconfig' -user root -exec chown openclaw:openclaw {} \; 2>/dev/null || true

  # Success marker
  - echo "Deployment completed at \$(date)" > /var/log/openclaw-deploy.log
EOF
}
