#!/usr/bin/env bash
# lib/common.sh - 公共函数模块（参数解析、输出格式化、错误处理）

# 全局变量默认值
S3V_REGION=""
S3V_PROFILE=""
S3V_OUTPUT="text"
S3V_VERBOSE="false"
S3V_YES="false"

# parse_global_args(): 解析全局参数，将非全局参数收集到 S3V_REMAINING_ARGS
parse_global_args() {
  S3V_REMAINING_ARGS=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --region)
        S3V_REGION="$2"
        shift 2
        ;;
      --profile)
        S3V_PROFILE="$2"
        shift 2
        ;;
      --output)
        S3V_OUTPUT="$2"
        shift 2
        ;;
      --verbose)
        S3V_VERBOSE="true"
        shift
        ;;
      --yes|-y)
        S3V_YES="true"
        shift
        ;;
      --help)
        S3V_REMAINING_ARGS+=("--help")
        shift
        ;;
      *)
        S3V_REMAINING_ARGS+=("$1")
        shift
        ;;
    esac
  done
}

# format_output(json_data, format): 根据 format 参数输出 json（jq 格式化）或 text 格式
# 参数:
#   $1 - json_data: JSON 字符串
#   $2 - format: 输出格式 (json 或 text)，可选，默认使用 S3V_OUTPUT
format_output() {
  local json_data="$1"
  local format="${2:-$S3V_OUTPUT}"

  if [[ "$format" == "json" ]]; then
    echo "$json_data" | jq .
  else
    # text 格式：将 JSON 扁平化为 key-value 行
    echo "$json_data" | jq -r '
      if type == "array" then
        .[] | to_entries[] | "\(.key)\t\(.value)"
      elif type == "object" then
        to_entries[] |
        if (.value | type) == "object" then
          "\(.key):", (.value | to_entries[] | "  \(.key)\t\(.value)")
        elif (.value | type) == "array" then
          "\(.key)\t\(.value | tostring)"
        else
          "\(.key)\t\(.value)"
        end
      else
        .
      end
    '
  fi
}

# print_error(message): 输出错误信息到 stderr
print_error() {
  echo "Error: $1" >&2
}

# print_verbose(message): 当 verbose 开启时输出调试信息
print_verbose() {
  if [[ "$S3V_VERBOSE" == "true" ]]; then
    echo "[VERBOSE] $1" >&2
  fi
}

# parse_bool_flag(flag_name, next_arg_or_empty)
# 输出: "true:N" or "false:N" where N is extra args consumed, or "error"
parse_bool_flag() {
  local flag_name="$1"
  local next="${2:-}"
  if [[ -z "$next" || "$next" == --* ]]; then
    echo "true:0"
  elif [[ "$next" == "true" ]]; then
    echo "true:1"
  elif [[ "$next" == "false" ]]; then
    echo "false:1"
  else
    print_error "Unknown option: $flag_name $next"
    echo "error"
  fi
}

# validate_required_args(arg_name, arg_value): 校验必需参数
validate_required_args() {
  local arg_name="$1"
  local arg_value="$2"
  if [[ -z "$arg_value" ]]; then
    print_error "Missing required parameter: $arg_name"
    return 1
  fi
  return 0
}

# validate_required(usage_msg, name1, value1, name2, value2, ...): 批量校验必需参数
validate_required() {
  local usage="$1"; shift
  while [[ $# -ge 2 ]]; do
    if [[ -z "$2" ]]; then
      print_error "Missing required parameter: $1"
      echo "Usage: $usage" >&2
      return 1
    fi
    shift 2
  done
}

confirm_action() {
  local msg="$1"
  if [[ "${S3V_YES:-false}" == "true" ]]; then return 0; fi
  printf '%s [y/N] ' "$msg" >&2
  local answer
  read -r answer
  [[ "$answer" =~ ^[Yy]$ ]]
}

check_deps() {
    local ok=true
    for cmd in jq curl perl; do
      if command -v "$cmd" >/dev/null 2>&1; then
        echo "✓ $cmd ($(command -v $cmd))"
      else
        echo "✗ $cmd not found"
        ok=false
      fi
    done
    if perl -MDigest::SHA -e '1' 2>/dev/null; then
      echo "✓ perl Digest::SHA module"
    else
      echo "✗ perl Digest::SHA module not found"
      ok=false
    fi
    if curl --write-out '%header{content-type}' --silent --output /dev/null https://example.com > /dev/null 2>&1; then
      echo "✓ curl %header{} support ($(curl --version | head -1 | awk '{print $2}'))"
    else
      echo "✗ curl %header{} not supported (requires 7.84+), current: $(curl --version | head -1 | awk '{print $2}')"
      ok=false
    fi
    $ok && exit 0 || exit 1
}
