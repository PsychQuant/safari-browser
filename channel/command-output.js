/**
 * The text of a tool result: what the command printed, and after `[stderr]` what it said there. A command can say on
 * stderr that it named no tab and used the one in front (#494), which the caller has to see.
 *
 * @param {string} stdout
 * @param {string} stderr
 * @returns {string}
 */
export function commandOutput(stdout, stderr) {
  const said = stderr.trim();
  return [stdout.trim(), said && `[stderr]\n${said}`].filter(Boolean).join("\n\n") || "(no output)";
}

/**
 * Why a command failed. One that ended by itself has said it on stderr, and else its exit code is all there is. One that
 * was stopped or did not start may have written a note before, so how it ended is said as well. The message of `error`
 * is not used: it has the path of the program.
 *
 * @param {{ stderr?: string | null, status?: number | null, signal?: string | null, error?: { code?: string } }} run the answer of `spawnSync`
 * @returns {string}
 */
export function commandFailure({ stderr, status, signal, error }) {
  const said = stderr?.trim();
  if (!error && !signal) return said || `exit ${status}`;
  const known = { ETIMEDOUT: "it took too long and was stopped", ENOENT: "the program was not found", ENOBUFS: "it printed too much and was stopped" };
  const end = error ? known[error.code] ?? `it could not be run (${error.code ?? "no code"})` : `it was ended by ${signal}`;
  return [said, end].filter(Boolean).join("\n\n");
}
