# T-240 part 2 (A-235): the lane-events hook. Sourced by the hook command in .claude/settings.json (Git Bash on Windows)
# for PreToolUse / PostToolUse / PostToolUseFailure / Notification / PreCompact (async) and StopFailure / SessionEnd (sync).
# Appends one JSON line per event to .cache/lane-events-$NET_LANE.jsonl:
#   {"ts":<unix s.ms>,"event":..,"session_id":..,"tool_name":..,"tool_use_id":..,"input":..,"duration_ms":..,
#    "error":..,"is_interrupt":..,"notification_type":..,"reason":..}
# (keys only when the event has them). tests/LaneLive folds it (LaneState.applyHook). Only the loops set NET_LANE, so an
# interactive or Architect session writes nothing. No subprocess: bash regex + $EPOCHREALTIME, so the cost is one shell.
# Observe only (A-236): it never blocks, fails or changes a tool call; every path exits 0.
[ -n "${NET_LANE:-}" ] || exit 0
_le_in=$(cat)
_le_dir="${CLAUDE_PROJECT_DIR:-.}/.cache"
_le_ts=${EPOCHREALTIME:-}
_le_ts=${_le_ts/,/.}
[ -n "$_le_ts" ] || _le_ts=$(date +%s)
_le_out="{\"ts\":$_le_ts"
# a top-level JSON string field, kept escaped as it was (the first match: top-level keys come before tool_input / response)
_le_str() {
	local re="\"$1\":\"(([^\"\\\\]|\\\\.)*)\""
	if [[ $_le_in =~ $re ]]; then _le_out+=",\"$2\":\"${BASH_REMATCH[1]}\""; fi
}
_le_raw() {
	local re="\"$1\":(-?[0-9.]+|true|false)"
	if [[ $_le_in =~ $re ]]; then _le_out+=",\"$2\":${BASH_REMATCH[1]}"; fi
}
_le_str hook_event_name event
_le_str session_id session_id
_le_str tool_name tool_name
_le_str tool_use_id tool_use_id
# the fields each event needs (a nested key in a tool's response can't leak into another event's line)
case "$_le_out" in
*'"event":"PreToolUse"'*)
	_le_str command input
	[[ $_le_out == *'"input":'* ]] || _le_str file_path input
	;;
*'"event":"PostToolUseFailure"'*)
	_le_str command input
	[[ $_le_out == *'"input":'* ]] || _le_str file_path input
	_le_raw duration_ms duration_ms
	_le_str error error
	_le_raw is_interrupt is_interrupt
	;;
*'"event":"PostToolUse"'*) _le_raw duration_ms duration_ms ;;
*'"event":"StopFailure"'*) _le_str error error ;;
*'"event":"Notification"'*) _le_str notification_type notification_type ;;
*'"event":"SessionEnd"'*) _le_str reason reason ;;
esac
[ -d "$_le_dir" ] || mkdir -p "$_le_dir" 2>/dev/null
printf '%s}\n' "$_le_out" >>"$_le_dir/lane-events-$NET_LANE.jsonl" 2>/dev/null
exit 0
