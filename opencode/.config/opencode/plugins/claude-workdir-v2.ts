/**
 * Meridian's prompt scrubber removes OpenCode's environment block. Preserve
 * the session's directory in the standalone <env> block its cwd parser reads.
 * Resolve per request: the shared server's cwd (and even this plugin's initial
 * location) is not necessarily the session's current project or worktree.
 */
type Context = {
  session: {
    get(input: { sessionID: string }): Promise<{
      location: { directory: string }
    }>
    hook(
      name: string,
      callback: (event: {
        sessionID: string
        system: { type: "text"; text: string }[]
      }) => Promise<void>,
      filter: { providerID: string },
    ): Promise<{ dispose(): Promise<void> }>
  }
}

export default {
  id: "claude-workdir-v2",
  async setup(ctx: Context) {
    const registrations = []
    try {
      for (const name of ["context", "compaction", "title", "generate"]) {
        registrations.push(await ctx.session.hook(name, async (event) => {
          const session = await ctx.session.get({ sessionID: event.sessionID })
          // A standalone block survives the bridge's preamble+env scrubber.
          // Put it first so Meridian cannot select a stale historical cwd.
          event.system.unshift({
            type: "text",
            text: `<env>\nWorking directory: ${session.location.directory}\n</env>`,
          })
        }, { providerID: "anthropic" }))
      }
    } catch (error) {
      await Promise.allSettled(registrations.map((hook) => hook.dispose()))
      throw error
    }
    return async () => {
      await Promise.all(registrations.map((hook) => hook.dispose()))
    }
  },
}
