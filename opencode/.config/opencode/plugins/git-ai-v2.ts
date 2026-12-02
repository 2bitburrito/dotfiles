/**
 * Git AI authorship checkpoints for OpenCode V2.
 *
 * This plugin integrates git-ai with OpenCode to track AI-generated code.
 * It uses the V2 tool execute.before and execute.after hooks to create
 * checkpoints that mark code changes as human or AI-authored.
 *
 * Installation:
 *   - Automatically installed by `git-ai install-hooks`
 *   - Or manually copy to ~/.config/opencode/plugins/git-ai.ts (global)
 *   - Or to .opencode/plugins/git-ai.ts (project-local)
 *
 * Requirements:
 *   - git-ai must be installed (path is injected at install time)
 *
 * @see https://github.com/git-ai-project/git-ai
 * @see https://opencode.ai/v2/docs/build/plugins
 */

import { spawn } from "child_process"
import { readFile, stat } from "fs/promises"
import { dirname, isAbsolute, join, resolve } from "path"

// Absolute path to git-ai binary, replaced at install time by `git-ai install-hooks`
const GIT_AI_BIN = "/home/hpalmer/.git-ai/bin/git-ai"
const CHECKPOINT_TIMEOUT_MS = 10_000
// The opencode preset reads V1's SQLite transcript layout. Use Git AI's
// agent-neutral contract so V2 supplies its actual session/model via the API.
const CHECKPOINT_ARGS = ["checkpoint", "agent-v1", "--hook-input", "stdin"]

type V2ToolEvent = {
  tool: string
  sessionID: string
  id: string
  input: unknown
  status?: "completed" | "error"
  result?: { metadata?: unknown }
}

// Structural typing avoids a runtime dependency on the obsolete V1 package.
type V2PluginContext = {
  location: { directory: string }
  session: {
    get(input: { sessionID: string }): Promise<{
      location: { directory: string }
      model?: { providerID: string; id: string }
    }>
  }
  tool: {
    hook(name: "execute.before" | "execute.after", callback: (event: V2ToolEvent) => Promise<void>): Promise<unknown>
  }
}

// Tools that modify files and should be tracked
const FILE_EDIT_TOOLS = new Set([
  "edit",
  "write",
  "patch",
  "multiedit",
  "apply_patch",
  "applypatch",
])

const APPLY_PATCH_FILE_PREFIXES = [
  "*** Update File: ",
  "*** Add File: ",
  "*** Delete File: ",
  "*** Move to: ",
]

const isEditTool = (toolName: string): boolean => FILE_EDIT_TOOLS.has(toolName.toLowerCase())

const isBashTool = (toolName: string): boolean => {
  const name = toolName.toLowerCase()
  return name === "bash" || name === "shell"
}

const normalizePath = (rawPath: string, cwd?: string): string | null => {
  const trimmed = rawPath.trim().replace(/^['"]|['"]$/g, "")
  if (!trimmed) {
    return null
  }

  const withoutScheme = trimmed
    .replace(/^file:\/\/localhost/, "")
    .replace(/^file:\/\//, "")

  const isWindowsAbs = /^[a-zA-Z]:[\\/]/.test(withoutScheme)
  if (isAbsolute(withoutScheme) || isWindowsAbs) {
    return withoutScheme
  }

  // Use provided cwd, or fall back to process.cwd() for relative paths
  const resolvedCwd = cwd || process.cwd()
  return join(resolvedCwd, withoutScheme)
}

const collectApplyPatchPaths = (raw: string, out: Set<string>): void => {
  for (const line of raw.split("\n")) {
    const trimmed = line.trim()
    for (const prefix of APPLY_PATCH_FILE_PREFIXES) {
      if (trimmed.startsWith(prefix)) {
        const path = trimmed.slice(prefix.length).trim().replace(/^['"]|['"]$/g, "")
        if (path) {
          out.add(path)
        }
      }
    }
  }
}

const collectToolPaths = (value: unknown, out: Set<string>): void => {
  if (typeof value === "string") {
    if (value.startsWith("file://")) {
      out.add(value)
    }
    collectApplyPatchPaths(value, out)
    return
  }

  if (Array.isArray(value)) {
    for (const item of value) {
      collectToolPaths(item, out)
    }
    return
  }

  if (!value || typeof value !== "object") {
    return
  }

  for (const [key, val] of Object.entries(value)) {
    const keyLower = key.toLowerCase()
    const isSinglePathKey = keyLower === "file_path" || keyLower === "filepath" || keyLower === "path" || keyLower === "fspath"
    const isMultiPathKey = keyLower === "files" || keyLower === "filepaths" || keyLower === "file_paths"

    if (isSinglePathKey && typeof val === "string") {
      out.add(val)
    } else if (isMultiPathKey) {
      if (typeof val === "string") {
        out.add(val)
      } else if (Array.isArray(val)) {
        for (const item of val) {
          if (typeof item === "string") {
            out.add(item)
          }
        }
      }
    }

    collectToolPaths(val, out)
  }
}

const extractFilePaths = (args: unknown, cwd?: string): string[] => {
  const rawPaths = new Set<string>()
  collectToolPaths(args, rawPaths)

  const normalizedPaths = new Set<string>()
  for (const rawPath of rawPaths) {
    const normalized = normalizePath(rawPath, cwd)
    if (normalized) {
      normalizedPaths.add(normalized)
    }
  }

  return [...normalizedPaths]
}

type ToolHookInput = {
  tool?: unknown
  sessionID?: unknown
  callID?: unknown
  args?: unknown
}

const asRecord = (value: unknown): Record<string, unknown> | undefined => {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    return undefined
  }

  return value as Record<string, unknown>
}

const hookString = (value: unknown): string => typeof value === "string" ? value : ""

const extractToolCwd = (args: Record<string, unknown> | undefined): string | undefined => {
  if (typeof args?.workdir === "string") return args.workdir
  if (typeof args?.cwd === "string") return args.cwd
  return undefined
}

const debugEnabled = (): boolean => {
  const value = process.env.GIT_AI_OPENCODE_DEBUG ?? process.env.GIT_AI_DEBUG
  return value === "1" || value?.toLowerCase() === "true"
}

const debugLog = (message: string, error?: unknown): void => {
  if (!debugEnabled()) {
    return
  }

  try {
    const detail = error instanceof Error
      ? `${error.name}: ${error.message}`
      : error === undefined
        ? ""
        : String(error)
    console.error(`[git-ai opencode] ${message}${detail ? `: ${detail}` : ""}`)
  } catch {
    // Debug logging must never be the reason a hook fails.
  }
}

const swallowHookErrors = <Args extends unknown[]>(
  label: string,
  hook: (...args: Args) => Promise<void>,
): ((...args: Args) => Promise<void>) => {
  return async (...args) => {
    try {
      await hook(...args)
    } catch (error) {
      // Attribution failures must be visible even when debug logging is off.
      console.error(`[git-ai opencode] ${label}`, error)
    }
  }
}

const runCheckpoint = (hookInput: string): Promise<void> => {
  return new Promise((resolve, reject) => {
    let settled = false
    let timeout: ReturnType<typeof setTimeout> | undefined
    const finish = (error: Error | null): void => {
      if (settled) {
        return
      }

      settled = true
      if (timeout) {
        clearTimeout(timeout)
      }
      if (error) {
        reject(error)
      } else {
        resolve()
      }
    }

    const child = spawn(GIT_AI_BIN, CHECKPOINT_ARGS, {
      stdio: ["pipe", "ignore", "pipe"],
    })

    timeout = setTimeout(() => {
      try {
        child.kill("SIGTERM")
      } catch (error) {
        debugLog("failed to kill timed-out checkpoint command", error)
      }
      finish(new Error(`git-ai checkpoint opencode timed out after ${CHECKPOINT_TIMEOUT_MS}ms`))
    }, CHECKPOINT_TIMEOUT_MS)

    const stderr: Buffer[] = []

    child.stderr.on("data", (chunk: Buffer) => stderr.push(chunk))
    child.stderr.on("error", (error) => {
      debugLog("failed to read checkpoint stderr", error)
    })
    child.stdin.on("error", () => {
      // The child may exit before stdin is fully written; close/error handling below reports failures.
    })
    child.on("error", finish)
    child.on("close", (code) => {
      if (code === 0) {
        finish(null)
        return
      }

      const stderrText = Buffer.concat(stderr).toString().trim()
      finish(new Error(`git-ai checkpoint opencode exited with ${code}${stderrText ? `: ${stderrText}` : ""}`))
    })

    child.stdin.end(hookInput)
  })
}

const createGitAiPlugin = (ctx: V2PluginContext) => {
  const defaultCwd = ctx.location.directory

  // Track pending calls by callID so we can reference them in the after hook
  const pendingCalls = new Map<string, { repoDir: string; sessionID: string; toolInput: unknown; model: string }>()

  const nearestExistingDirectory = async (pathHint: string): Promise<string | null> => {
    let candidate = pathHint
    while (candidate) {
      try {
        const fileStat = await stat(candidate)
        return fileStat.isDirectory() ? candidate : dirname(candidate)
      } catch (error) {
        debugLog(`failed to stat path while resolving git repo from ${candidate}`, error)
      }

      const parent = dirname(candidate)
      if (parent === candidate) {
        break
      }
      candidate = parent
    }

    return null
  }

  const isGitDirPointer = async (gitFilePath: string, worktreeDir: string): Promise<boolean> => {
    try {
      const firstLine = (await readFile(gitFilePath, "utf8")).split(/\r?\n/, 1)[0]?.trim() ?? ""
      if (!firstLine.toLowerCase().startsWith("gitdir:")) {
        return false
      }

      const gitDir = firstLine.slice("gitdir:".length).trim()
      if (!gitDir) {
        return false
      }

      const gitDirPath = isAbsolute(gitDir) || /^[a-zA-Z]:[\\/]/.test(gitDir)
        ? gitDir
        : resolve(worktreeDir, gitDir)
      return (await stat(gitDirPath)).isDirectory()
    } catch (error) {
      debugLog(`failed to read gitdir pointer from ${gitFilePath}`, error)
      return false
    }
  }

  const hasGitMetadata = async (dir: string): Promise<boolean> => {
    const marker = join(dir, ".git")
    try {
      const fileStat = await stat(marker)
      if (fileStat.isDirectory()) {
        return true
      }

      if (fileStat.isFile()) {
        return await isGitDirPointer(marker, dir)
      }
    } catch (error) {
      debugLog(`failed to inspect git metadata at ${marker}`, error)
    }

    return false
  }

  // Helper to find git repo root from a file path or directory
  const findGitRepo = async (pathHint: string): Promise<string | null> => {
    let dir = await nearestExistingDirectory(pathHint)
    while (dir) {
      if (await hasGitMetadata(dir)) {
        return dir
      }

      const parent = dirname(dir)
      if (parent === dir) {
        break
      }
      dir = parent
    }

    return null
  }

  const resolveCwd = (cwd?: string): string => {
    if (!cwd) {
      return defaultCwd
    }

    return normalizePath(cwd, defaultCwd) || defaultCwd
  }

  const resolveRepoDir = async (filePaths: string[], cwd?: string): Promise<string | null> => {
    const seenHints = new Set<string>()
    const findGitRepoOnce = async (pathHint: string | undefined): Promise<string | null> => {
      if (!pathHint || seenHints.has(pathHint)) {
        return null
      }

      seenHints.add(pathHint)
      return await findGitRepo(pathHint)
    }

    for (const filePath of filePaths) {
      const repo = await findGitRepoOnce(filePath)
      if (repo) {
        return repo
      }
    }

    const fromCwd = await findGitRepoOnce(cwd)
    if (fromCwd) {
      return fromCwd
    }

    const fromDefaultCwd = await findGitRepoOnce(defaultCwd)
    if (fromDefaultCwd) {
      return fromDefaultCwd
    }

    const fromProcessCwd = await findGitRepoOnce(process.cwd())
    if (fromProcessCwd) {
      return fromProcessCwd
    }

    return null
  }

  const extractMetadataFilePaths = (metadata: unknown, cwd?: string): string[] => {
    if (!metadata || typeof metadata !== "object") {
      return []
    }

    const files = (metadata as { files?: unknown }).files
    if (!Array.isArray(files)) {
      return []
    }

    const paths = new Set<string>()
    for (const file of files) {
      if (!file || typeof file !== "object") {
        continue
      }

      const filePath = (file as { filePath?: unknown; path?: unknown }).filePath ?? (file as { path?: unknown }).path
      if (typeof filePath === "string") {
        const normalized = normalizePath(filePath, cwd ?? defaultCwd)
        if (normalized) {
          paths.add(normalized)
        }
      }
    }

    return [...paths]
  }

  const withMetadataFilePaths = (toolInput: unknown, filePaths: string[]): unknown => {
    if (filePaths.length === 0) {
      return toolInput
    }

    if (toolInput && typeof toolInput === "object" && !Array.isArray(toolInput)) {
      return {
        ...toolInput,
        file_paths: filePaths,
      }
    }

    return {
      input: toolInput,
      file_paths: filePaths,
    }
  }

  return {
    "tool.execute.before": swallowHookErrors(
      "pre-tool checkpoint failed",
      async (input: ToolHookInput, output?: { args?: unknown }) => {
        const toolName = hookString(input.tool)
        const isTrackedEdit = isEditTool(toolName)
        const isTrackedBash = isBashTool(toolName)
        if (!isTrackedEdit && !isTrackedBash) {
          return
        }

        const callID = hookString(input.callID)
        const sessionID = hookString(input.sessionID)
        const toolInput = output?.args ?? input.args
        const session = await ctx.session.get({ sessionID })
        const toolCwd = resolveCwd(extractToolCwd(asRecord(toolInput)) ?? session.location.directory)
        const filePaths = isTrackedEdit ? extractFilePaths(toolInput, toolCwd) : []
        const repoDir = await resolveRepoDir(filePaths, toolCwd)
        if (!repoDir) {
          return
        }

        const model = session.model ? `${session.model.providerID}/${session.model.id}` : "unknown"
        pendingCalls.set(`${sessionID}:${callID}`, { repoDir, sessionID, toolInput, model })

        const hookInput = JSON.stringify({
          type: isTrackedBash ? "pre_shell_command" : "human",
          repo_working_dir: repoDir,
          will_edit_filepaths: filePaths,
          agent_name: "opencode",
          model,
          conversation_id: sessionID,
          tool_use_id: callID,
          command: asRecord(toolInput)?.command,
        })
        await runCheckpoint(hookInput)
      },
    ),

    "tool.execute.after": swallowHookErrors(
      "post-tool checkpoint failed",
      async (input: ToolHookInput, output?: { metadata?: unknown }) => {
        const toolName = hookString(input.tool)
        if (!isEditTool(toolName) && !isBashTool(toolName)) {
          return
        }

        const callID = hookString(input.callID)
        const key = `${hookString(input.sessionID)}:${callID}`
        const callInfo = pendingCalls.get(key)
        pendingCalls.delete(key)

        if (!callInfo) {
          debugLog(`skipping post-tool checkpoint without matching pre-tool call for ${callID}`)
          return
        }

        const toolCwd = callInfo.repoDir
        const metadataFilePaths = extractMetadataFilePaths(output?.metadata, toolCwd)
        const toolInput = withMetadataFilePaths(callInfo.toolInput, metadataFilePaths)

        const hookInput = JSON.stringify({
          type: isBashTool(toolName) ? "post_shell_command" : "ai_agent",
          repo_working_dir: callInfo.repoDir,
          edited_filepaths: extractFilePaths(toolInput, toolCwd),
          agent_name: "opencode",
          model: callInfo.model,
          conversation_id: callInfo.sessionID,
          tool_use_id: callID,
          command: asRecord(toolInput)?.command,
        })
        await runCheckpoint(hookInput)
      },
    ),
  }
}

export default {
  id: "git-ai",
  async setup(ctx: V2PluginContext) {
    const hooks = createGitAiPlugin(ctx)
    await ctx.tool.hook("execute.before", async (event) => {
      await hooks["tool.execute.before"]({
        tool: event.tool, sessionID: event.sessionID, callID: event.id, args: event.input,
      })
    })
    await ctx.tool.hook("execute.after", async (event) => {
      // A failed tool may have made partial changes, so checkpoint it too.
      await hooks["tool.execute.after"]({
        tool: event.tool, sessionID: event.sessionID, callID: event.id, args: event.input,
      }, { metadata: event.status === "completed" ? event.result?.metadata : undefined })
    })
    console.info("[git-ai opencode] V2 checkpoint hooks registered")
  },
}
