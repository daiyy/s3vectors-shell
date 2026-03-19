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
  --metric <metric>         Distance Metric: euclidean | cosine (required)

Example:
  s3v index create --bucket my-bucket --name my-index --dimension 384 --metric euclidean
EOF
}

# index list 帮助信息
show_index_list_help() {
  cat <<EOF
Usage: s3v index list --bucket <bucket-name>

List all vector indexes in a bucket.

Parameters:
  --bucket <bucket-name>         Name of the vector bucket (required)
Optional Parameters:
  --max-results <max-results>    The maximum number of items to be returned in the response
  --next-token <next-token>      The previous pagination token
  --prefix <prefix>              Limits the response to vector indexes that begin with the specified prefix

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
  local bucket="" name="" dimension="" metric=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --name) name="$2"; shift 2 ;;
      --dimension) dimension="$2"; shift 2 ;;
      --metric) metric="$2"; shift 2 ;;
      --help|-h) show_index_create_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_index_create_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v index create --bucket <bucket-name> --name <index-name> --dimension <dim> --metric <metric>" >&2
    return 1
  fi
  if ! validate_required_args "--name" "$name"; then
    echo "Usage: s3v index create --bucket <bucket-name> --name <index-name> --dimension <dim> --metric <metric>" >&2
    return 1
  fi
  if ! validate_required_args "--dimension" "$dimension"; then
    echo "Usage: s3v index create --bucket <bucket-name> --name <index-name> --dimension <dim> --metric <metric>" >&2
    return 1
  fi
  if ! validate_required_args "--metric" "$metric"; then
    echo "Usage: s3v index create --bucket <bucket-name> --name <index-name> --dimension <dim> --metric <metric>" >&2
    return 1
  fi

  local body
  body=$(jq -n \
    --arg bucket "$bucket" \
    --arg name "$name" \
    --argjson dim "$dimension" \
    --arg metric "$metric" \
    '{"dataType":"float32","vectorBucketName":$bucket,"indexName":$name,"dimension":$dim,"distanceMetric":$metric}')

  local response
  response=$(api_call "POST" "/CreateIndex" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local index_arn dim distance_metric creation_date
    index_arn=$(echo "$response" | jq -r '.indexArn // empty')

    echo "Vector Index: ${name}"
    [[ -n "$index_arn" ]] && echo "  ARN: ${index_arn}"
  fi
}

# cmd_index_list(): 列出向量索引
cmd_index_list() {
  local bucket=""
  # optional
  local max_results="" next_token="" prefix=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --max-results) max_results="$2"; shift 2 ;;
      --next-token) next_token="$2"; shift 2 ;;
      --prefix) prefix="$2"; shift 2 ;;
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

  local body
  body=$(jq -n --arg bucket "$bucket" '{"vectorBucketName": $bucket}')
  [[ -n "$max_results" ]]      && body=$(echo "$body" | jq --argjson v "$max_results" '. + {maxResults: $v}')
  [[ -n "$next_token" ]]       && body=$(echo "$body" | jq --arg v "$next_token" '. + {nextToken: $v}')
  [[ -n "$prefix" ]]           && body=$(echo "$body" | jq --arg v "$prefix" '. + {prefix: $v}')

  local response
  response=$(api_call "POST" "/ListIndexes" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local count
    count=$(echo "$response" | jq -r '.indexes | length')

    if [[ "$count" -eq 0 ]]; then
      echo "No vector indexes found in bucket '${bucket}'."
      return 0
    fi

    echo "Vector Indexes in '${bucket}':"
    local i
    for ((i = 0; i < count; i++)); do
      local index_name creation_date
      index_name=$(echo "$response" | jq -r ".indexes[$i].indexName")
      creation_time=$(echo "$response" | jq -r ".indexes[$i].creationTime // empty")

      echo "  - ${index_name}"
      [[ -n "$creation_time" ]] && echo "    Created: ${creation_time}"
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

  local body
  body=$(jq -n --arg bucket "$bucket" --arg name "$name" '{"vectorBucketName":$bucket,"indexName":$name}')

  local response
  response=$(api_call "POST" "/GetIndex" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local index_name index_arn dim distance_metric creation_date
    index_name=$(echo "$response" | jq -r '.index.indexName // empty')
    index_arn=$(echo "$response" | jq -r '.index.indexArn // empty')
    dim=$(echo "$response" | jq -r '.index.dimension // empty')
    distance_metric=$(echo "$response" | jq -r '.index.distanceMetric // empty')
    creation_time=$(echo "$response" | jq -r '.index.creationTime // empty')

    echo "Vector Index: ${index_name}"
    [[ -n "$index_arn" ]] && echo "  ARN: ${index_arn}"
    [[ -n "$dim" ]] && echo "  Dimension: ${dim}"
    [[ -n "$distance_metric" ]] && echo "  Distance Metric: ${distance_metric}"
    [[ -n "$creation_time" ]] && echo "  Created: ${creation_time}"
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

  local body
  body=$(jq -n --arg bucket "$bucket" --arg name "$name" '{"vectorBucketName":$bucket,"indexName":$name}')

  api_call "POST" "/DeleteIndex" "$body" > /dev/null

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
