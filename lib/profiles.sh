# shellcheck shell=bash
# Profiles hold launch options only: no secrets, scripts, or network rules.
profile_dir="${XDG_CONFIG_HOME:-$HOME/.config}/sbxw/profiles"
profile_keys=' agent no-folder gitea model instructions instructions-mode '

valid_profile_name() {
    [[ $1 =~ ^[a-z0-9][a-z0-9._-]*$ ]]
}

profile_file() {
    printf '%s/%s.env' "$profile_dir" "$1"
}

# Reads profile $1 into profile_agent, profile_no_folder, profile_gitea,
# profile_model, profile_instructions, and profile_instructions_mode. The two
# flags are set to 1 when true and left empty when false.
load_profile() {
    local name=$1 file i key value
    valid_profile_name "$name" ||
        die "Invalid profile name: $name. Use lowercase letters, numbers, dots, dashes, or underscores."
    file=$(profile_file "$name")
    [[ -f $file ]] || die "No profile named $name. Profiles are in $profile_dir."
    read_kv_file "$file" '[a-z][a-z-]*'
    profile_agent='' profile_no_folder='' profile_gitea='' profile_model=''
    profile_instructions='' profile_instructions_mode=''
    for ((i = 0; i < ${#kv_keys[@]}; i++)); do
        key=${kv_keys[i]}
        value=${kv_values[i]}
        case $profile_keys in
            *" $key "*) ;;
            *) die "Unknown profile key in $file: $key" ;;
        esac
        case $key in
            agent)
                harness_known "$value" || die "Unknown agent in $file: $value"
                profile_agent=$value
                ;;
            no-folder|gitea)
                case $value in
                    true) value=1 ;;
                    false) value= ;;
                    *) die "$key in $file must be true or false." ;;
                esac
                if [[ $key == no-folder ]]; then profile_no_folder=$value; else profile_gitea=$value; fi
                ;;
            model)
                [[ $value =~ ^[A-Za-z0-9._/:-]+$ ]] ||
                    die "model in $file contains characters that are not allowed."
                profile_model=$value
                ;;
            instructions)
                [[ -n $value && $value != *:* ]] ||
                    die "instructions in $file must be a folder path without ':'."
                profile_instructions=$value
                ;;
            instructions-mode)
                case $value in
                    file|tree) profile_instructions_mode=$value ;;
                    *) die "instructions-mode in $file must be file or tree." ;;
                esac
                ;;
        esac
    done
    [[ -n $profile_agent ]] || die "Profile $name has no agent. Add agent=opencode or agent=copilot."
}

# Writes the current launch options as profile $1. Uses agent, no_folder,
# use_gitea, model_override, instructions_path, and instructions_mode. An
# instructions folder is saved as an absolute path.
save_profile() {
    local name=$1 file tmp
    valid_profile_name "$name" ||
        die "Invalid profile name: $name. Use lowercase letters, numbers, dots, dashes, or underscores."
    if [[ -n $instructions_path ]]; then
        resolve_folder "$instructions_path"
        instructions_path=$resolved_folder
    fi
    mkdir -p -- "$profile_dir"
    file=$(profile_file "$name")
    tmp=$(mktemp "$profile_dir/.profile.XXXXXX")
    {
        printf 'agent=%s\n' "$agent"
        if [[ -n $no_folder ]]; then printf 'no-folder=true\n'; else printf 'no-folder=false\n'; fi
        if [[ -n $use_gitea ]]; then printf 'gitea=true\n'; else printf 'gitea=false\n'; fi
        [[ -z $model_override ]] || printf 'model=%s\n' "$model_override"
        [[ -z $instructions_path ]] || printf 'instructions=%s\n' "$instructions_path"
        [[ -z $instructions_path ]] || printf 'instructions-mode=%s\n' "$instructions_mode"
    } > "$tmp"
    mv -- "$tmp" "$file"
    printf 'Saved profile %s to %s.\n' "$name" "$file" >&2
}
