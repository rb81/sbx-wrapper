# shellcheck shell=bash
# Launches the agent of harness $1 in sandbox $2, with the remaining arguments
# passed to the agent. Sets agent_status to the agent's exit status.
launch_sandbox() {
    local agent=$1 name=$2 server
    agent_status=0
    shift 2
    harness_known "$agent" ||
        die "'$name' uses $agent, which sbxw does not support."

    load_sandbox_config "$name"
    apply_sandbox_config "$agent"

    if [[ -n ${instructions_path:-} && -z ${instructions_dir:-} ]]; then
        prepare_instructions "$instructions_path" "${instructions_mode:-file}"
    fi

    for server in ${mcp_servers[@]+"${mcp_servers[@]}"}; do
        sbx mcp load "$server" --sandbox "$name"
    done

    read_record "$name"
    prepare_attachments "$name"
    if [[ -n ${instructions_dir:-} ]]; then
        attach_folder "$name" "$instructions_dir" ro once
    fi
    "${agent}_prepare" "$name"
    "${agent}_run" "$name" "$@"
}
