#!/usr/bin/env bash
# commands/index.sh - index 子命令实现

# 顶层 index 帮助信息
show_index_help() {
  cat <<EOF
Usage: s3v index <action> [options]

Actions:
  create    Create a vector index
  list      List all vector indexes in a bucket
  get       Get vector index details
  delete    Delete a vector index

Run 's3v index <action> --help' for more information.
EOF
}

# index create 帮助信息
show_index_create_help() {
  cat <<EOF
Usage: s3v index create --bucket <bucket-name> --name <index-name> --dimension <dim>

Create a new vector index in a bucket.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)
  --name <index-name>       Name of the vector index to create (required)
  --dimension <dim>         Vector dimension (required)

Example:
  s3v index create --bucket my-bucket --name my-index --dimension 384
EOF
}

# index list 帮助信息
show_index_list_help() {
  cat <<EOF
Usage: s3v index list --bucket <bucket-name>

List all vector indexes in a bucket.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)

Example:
  s3v index list --bucket my-bucket
EOF
}

# index get 帮助信息
show_index_get_help() {
  cat <<EOF
Usage: s3v index get --bucket <bucket-name> --name <index-name>

Get details of a vector index.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)
  --name <index-name>       Name of the vector index (required)

Example:
  s3v index get --bucket my-bucket --name my-index
EOF
}

# index delete 帮助信息
show_index_delete_help() {
  cat <<EOF
Usage: s3v index delete --bucket <bucket-name> --name <index-name>

Delete a vector index.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)
  --name <index-name>       Name of the vector index to delete (required)

Example:
  s3v index delete --bucket my-bucket --name my-index
EOF
}

# cmd_index_create(): 创建向量索引
cmd_index_create() {
  local bucket="" name="" dimension=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --name) name="$2"; shift 2 ;;
      --dimension) dimension="$2"; shift 2 ;;
      --help|-h) show_index_create_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_index_create_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v index create --bucket <bucket-name> --name <index-name> --dimension <dim>" >&2
    return 1
  fi
  if ! validate_required_args "--name" "$name"; then
    echo "Usage: s3v index create --bucket <bucket-name> --name <index-name> --dimension <dim>" >&2
    return 1
  fi
  if ! validate_required_args "--dimension" "$dimension"; then
    echo "Usage: s3v index create --bucket <bucket-name> --name <index-name> --dimension <dim>" >&2
    return 1
  fi

  local body
  body=$(printf '{"vectorIndexName":"%s","dimension":%s}' "$name" "$dimension")

  local response
  response=$(api_call "POST" "/buckets/${bucket}/indexes" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local index_name index_arn dim distance_metric creation_date
    index_name=$(echo "$response" | jq -r '.vectorIndexName // empty')
    index_arn=$(echo "$response" | jq -r '.vectorIndexArn // empty')
    dim=$(echo "$response" | jq -r '.dimension // empty')
    distance_metric=$(echo "$response" | jq -r '.distanceMetric // empty')
    creation_date=$(echo "$response" | jq -r '.creationDate // empty')

    echo "Vector Index: ${index_name}"
    [[ -n "$index_arn" ]] && echo "  ARN: ${index_arn}"
    [[ -n "$dim" ]] && echo "  Dimension: ${dim}"
    [[ -n "$distance_metric" ]] && echo "  Distance Metric: ${distance_metric}"
    [[ -n "$creation_date" ]] && echo "  Created: ${creation_date}"
  fi
}

# cmd_index_list(): 列出向量索引
cmd_index_list() {
  local bucket=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --help|-h) show_index_list_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_index_list_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v index list --bucket <bucket-name>" >&2
    return 1
  fi

  local response
  response=$(api_call "GET" "/buckets/${bucket}/indexes")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local count
    count=$(echo "$response" | jq -r '.vectorIndexes | length')

    if [[ "$count" -eq 0 ]]; then
      echo "No vector indexes found in bucket '${bucket}'."
      return 0
    fi

    echo "Vector Indexes in '${bucket}':"
    local i
    for ((i = 0; i < count; i++)); do
      local index_name creation_date
      index_name=$(echo "$response" | jq -r ".vectorIndexes[$i].vectorIndexName")
      creation_date=$(echo "$response" | jq -r ".vectorIndexes[$i].creationDate // empty")

      echo "  - ${index_name}"
      [[ -n "$creation_date" ]] && echo "    Created: ${creation_date}"
    done
  fi
}

# cmd_index_get(): 获取向量索引详情
cmd_index_get() {
  local bucket="" name=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --name) name="$2"; shift 2 ;;
      --help|-h) show_index_get_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_index_get_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v index get --bucket <bucket-name> --name <index-name>" >&2
    return 1
  fi
  if ! validate_required_args "--name" "$name"; then
    echo "Usage: s3v index get --bucket <bucket-name> --name <index-name>" >&2
    return 1
  fi

  local response
  response=$(api_call "GET" "/buckets/${bucket}/indexes/${name}")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local index_name index_arn dim distance_metric creation_date
    index_name=$(echo "$response" | jq -r '.vectorIndexName // empty')
    index_arn=$(echo "$response" | jq -r '.vectorIndexArn // empty')
    dim=$(echo "$response" | jq -r '.dimension // empty')
    distance_metric=$(echo "$response" | jq -r '.distanceMetric // empty')
    creation_date=$(echo "$response" | jq -r '.creationDate // empty')

    echo "Vector Index: ${index_name}"
    [[ -n "$index_arn" ]] && echo "  ARN: ${index_arn}"
    [[ -n "$dim" ]] && echo "  Dimension: ${dim}"
    [[ -n "$distance_metric" ]] && echo "  Distance Metric: ${distance_metric}"
    [[ -n "$creation_date" ]] && echo "  Created: ${creation_date}"
  fi
}

# cmd_index_delete(): 删除向量索引
cmd_index_delete() {
  local bucket="" name=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --name) name="$2"; shift 2 ;;
      --help|-h) show_index_delete_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_index_delete_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v index delete --bucket <bucket-name> --name <index-name>" >&2
    return 1
  fi
  if ! validate_required_args "--name" "$name"; then
    echo "Usage: s3v index delete --bucket <bucket-name> --name <index-name>" >&2
    return 1
  fi

  api_call "DELETE" "/buckets/${bucket}/indexes/${name}" > /dev/null

  echo "Vector index '${name}' deleted successfully from bucket '${bucket}'."
}

# cmd_index(): index 子命令入口，解析 action 并路由
cmd_index() {
  if [[ $# -eq 0 ]] || [[ "$1" == "--help" ]] || [[ "$1" == "-h" ]]; then
    show_index_help
    return 0
  fi

  local action="$1"
  shift

  case "$action" in
    create) cmd_index_create "$@" ;;
    list) cmd_index_list "$@" ;;
    get) cmd_index_get "$@" ;;
    delete) cmd_index_delete "$@" ;;
    *)
      print_error "Unknown index action: ${action}"
      echo "" >&2
      show_index_help >&2
      return 1
      ;;
  esac
}
