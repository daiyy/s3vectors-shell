#!/usr/bin/env bash
# commands/vector.sh - vector 子命令实现

# 顶层 vector 帮助信息
show_vector_help() {
  cat <<EOF
Usage: s3v vector <action> [options]

Actions:
  put       Put a vector into an index
  get       Get a vector from an index
  delete    Delete a vector from an index
  list      List all vectors in an index

Run 's3v vector <action> --help' for more information.
EOF
}

# vector put 帮助信息
show_vector_put_help() {
  cat <<EOF
Usage: s3v vector put --bucket <bucket-name> --index <index-name> --key <key> --data <vector-json> [--metadata <metadata-json>]

Put a vector into an index.

Parameters:
  --bucket <bucket-name>       Name of the vector bucket (required)
  --index <index-name>         Name of the vector index (required)
  --key <key>                  Vector key identifier (required)
  --data <vector-json>         Vector data as JSON array (required)
  --metadata <metadata-json>   Optional metadata as JSON object

Example:
  s3v vector put --bucket my-bucket --index my-index --key doc-001 --data '[0.1,0.2,0.3]' --metadata '{"title":"example"}'
EOF
}

# vector get 帮助信息
show_vector_get_help() {
  cat <<EOF
Usage: s3v vector get --bucket <bucket-name> --index <index-name> --key <key>

Get a vector from an index.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)
  --index <index-name>      Name of the vector index (required)
  --key <key>               Vector key identifier (required)

Example:
  s3v vector get --bucket my-bucket --index my-index --key doc-001
EOF
}

# vector delete 帮助信息
show_vector_delete_help() {
  cat <<EOF
Usage: s3v vector delete --bucket <bucket-name> --index <index-name> --key <key>

Delete a vector from an index.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)
  --index <index-name>      Name of the vector index (required)
  --key <key>               Vector key identifier (required)

Example:
  s3v vector delete --bucket my-bucket --index my-index --key doc-001
EOF
}

# vector list 帮助信息
show_vector_list_help() {
  cat <<EOF
Usage: s3v vector list --bucket <bucket-name> --index <index-name>

List all vectors in an index.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)
  --index <index-name>      Name of the vector index (required)

Example:
  s3v vector list --bucket my-bucket --index my-index
EOF
}

# cmd_vector_put(): 写入向量
cmd_vector_put() {
  local bucket="" index="" key="" data="" metadata=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --key) key="$2"; shift 2 ;;
      --data) data="$2"; shift 2 ;;
      --metadata) metadata="$2"; shift 2 ;;
      --help|-h) show_vector_put_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_vector_put_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v vector put --bucket <bucket-name> --index <index-name> --key <key> --data <vector-json>" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v vector put --bucket <bucket-name> --index <index-name> --key <key> --data <vector-json>" >&2
    return 1
  fi
  if ! validate_required_args "--key" "$key"; then
    echo "Usage: s3v vector put --bucket <bucket-name> --index <index-name> --key <key> --data <vector-json>" >&2
    return 1
  fi
  if ! validate_required_args "--data" "$data"; then
    echo "Usage: s3v vector put --bucket <bucket-name> --index <index-name> --key <key> --data <vector-json>" >&2
    return 1
  fi

  local body
  if [[ -n "$metadata" ]]; then
    body=$(jq -n --arg k "$key" --argjson d "$data" --argjson m "$metadata" \
      '{"key":$k,"data":{"float32":$d},"metadata":$m}')
  else
    body=$(jq -n --arg k "$key" --argjson d "$data" \
      '{"key":$k,"data":{"float32":$d}}')
  fi

  local response
  response=$(api_call "PUT" "/buckets/${bucket}/indexes/${index}/vectors" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    echo "Vector '${key}' put successfully into index '${index}'."
  fi
}

# cmd_vector_get(): 获取向量
cmd_vector_get() {
  local bucket="" index="" key=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --key) key="$2"; shift 2 ;;
      --help|-h) show_vector_get_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_vector_get_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v vector get --bucket <bucket-name> --index <index-name> --key <key>" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v vector get --bucket <bucket-name> --index <index-name> --key <key>" >&2
    return 1
  fi
  if ! validate_required_args "--key" "$key"; then
    echo "Usage: s3v vector get --bucket <bucket-name> --index <index-name> --key <key>" >&2
    return 1
  fi

  local response
  response=$(api_call "GET" "/buckets/${bucket}/indexes/${index}/vectors/${key}")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local vec_key vec_data vec_metadata
    vec_key=$(echo "$response" | jq -r '.key // empty')
    vec_data=$(echo "$response" | jq -r '.data.float32 // empty')
    vec_metadata=$(echo "$response" | jq -r '.metadata // empty')

    echo "Vector: ${vec_key}"
    [[ -n "$vec_data" ]] && echo "  Data: ${vec_data}"
    if [[ -n "$vec_metadata" && "$vec_metadata" != "null" ]]; then
      echo "  Metadata: ${vec_metadata}"
    fi
  fi
}

# cmd_vector_delete(): 删除向量
cmd_vector_delete() {
  local bucket="" index="" key=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --key) key="$2"; shift 2 ;;
      --help|-h) show_vector_delete_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_vector_delete_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v vector delete --bucket <bucket-name> --index <index-name> --key <key>" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v vector delete --bucket <bucket-name> --index <index-name> --key <key>" >&2
    return 1
  fi
  if ! validate_required_args "--key" "$key"; then
    echo "Usage: s3v vector delete --bucket <bucket-name> --index <index-name> --key <key>" >&2
    return 1
  fi

  api_call "DELETE" "/buckets/${bucket}/indexes/${index}/vectors/${key}" > /dev/null

  echo "Vector '${key}' deleted successfully from index '${index}'."
}

# cmd_vector_list(): 列出向量
cmd_vector_list() {
  local bucket="" index=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --help|-h) show_vector_list_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_vector_list_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v vector list --bucket <bucket-name> --index <index-name>" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v vector list --bucket <bucket-name> --index <index-name>" >&2
    return 1
  fi

  local response
  response=$(api_call "GET" "/buckets/${bucket}/indexes/${index}/vectors")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local count
    count=$(echo "$response" | jq -r '.vectors | length')

    if [[ "$count" -eq 0 ]]; then
      echo "No vectors found in index '${index}'."
      return 0
    fi

    echo "Vectors in '${index}':"
    local i
    for ((i = 0; i < count; i++)); do
      local vec_key
      vec_key=$(echo "$response" | jq -r ".vectors[$i].key")
      echo "  - ${vec_key}"
    done
  fi
}

# cmd_vector(): vector 子命令入口，解析 action 并路由
cmd_vector() {
  if [[ $# -eq 0 ]] || [[ "$1" == "--help" ]] || [[ "$1" == "-h" ]]; then
    show_vector_help
    return 0
  fi

  local action="$1"
  shift

  case "$action" in
    put) cmd_vector_put "$@" ;;
    get) cmd_vector_get "$@" ;;
    delete) cmd_vector_delete "$@" ;;
    list) cmd_vector_list "$@" ;;
    *)
      print_error "Unknown vector action: ${action}"
      echo "" >&2
      show_vector_help >&2
      return 1
      ;;
  esac
}
