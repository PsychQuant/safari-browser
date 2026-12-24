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
 * Why a command failed: what it said on stderr, and else how it ended. The path of the program is not in it.
 *
 * @param {string | null | undefined} stderr
 * @param {number | string | null} end the exit code, the signal, or why it did not start or was stopped
 * @returns {string}
 */
export function commandFailure(stderr, end) {
  return stderr?.trim() || (typeof end === "number" ? `exit ${end}` : String(end));
}
