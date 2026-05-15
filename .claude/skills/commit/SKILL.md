# Commit Roblox Changes

Stages and commits changes in the Roblox project using a conventional commit message.

## Steps

1. **Run git status** to see all modified, new, and deleted files:
   ```
   git status
   ```

2. **Group related changes** into logical categories:
   - `feat`: new scripts, new modules, new game systems
   - `fix`: bug fixes in existing scripts or logic
   - `refactor`: restructuring without behavior change
   - `config`: changes to Config.luau, Types.luau, or CLAUDE.md
   - `chore`: Rojo config, project structure, non-code files

3. **Write a conventional commit message** using this format:
   ```
   <type>(<scope>): <short description>

   <body — list the specific scripts/modules changed and what changed>

   Co-Authored-By: Claude Sonnet 4.6 <noreply@anthropic.com>
   ```
   - `scope` should be the system name: `hitbox`, `dungeon`, `darkness`, `game-manager`, `config`, etc.
   - Keep the subject line under 72 characters
   - Body lines should describe what changed in each file (e.g., "SwordHitbox: add segment overlap validation")

4. **Stage and commit** the grouped changes:
   ```powershell
   git add <specific files>
   git commit -m "$(cat <<'EOF'
   <message here>
   EOF
   )"
   ```
   Always add files by name — never `git add .` or `git add -A`.

## Rules

- Never skip pre-commit hooks (`--no-verify`)
- Never amend published commits
- If nothing has changed, report that and skip the commit
- If there are unrelated changes, make separate commits per logical group
- Do not commit `.env`, secrets, or binary assets unless explicitly asked
