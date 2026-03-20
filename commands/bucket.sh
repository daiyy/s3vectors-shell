#!/usr/bin/env bash
# commands/bucket.sh - bucket 子命令实现

# 顶层 bucket 帮助信息
show_bucket_help() {
  cat <<EOF
Usage: s3v bucket <action> [options]

Actions:
  create    Create a vector bucket
  list      List all vector buckets
  get       Get vector bucket details
  delete    Delete a vector bucket
  count     Count total vector buckets

Run 's3v bucket <action> --help' for more information.
EOF
}

# bucket create 帮助信息
show_bucket_create_help() {
  cat <<EOF
Usage: s3v bucket create --name <bucket-name>

Create a new vector bucket.

Parameters:
  --name <bucket-name>    Name of the vector bucket to create (required)

Example:
  s3v bucket create --name my-vector-bucket
EOF
}

# bucket list 帮助信息
show_bucket_list_help() {
  cat <<EOF
Usage: s3v bucket list

List all vector buckets in the current account.

Optional Parameters:
  --max-results <max-results>    The maximum number of items to be returned in the response
  --next-token <next-token>      The previous pagination token
  --prefix <prefix>              Limits the response to vector buckets that begin with the specified prefix
  --all                          Automatically paginate through all results (mutually exclusive with --next-token)

Example:
  s3v bucket list
EOF
}

# bucket get 帮助信息
show_bucket_get_help() {
  cat <<EOF
Usage: s3v bucket get --name <bucket-name>

Get details of a vector bucket.

Parameters:
  --name <bucket-name>    Name of the vector bucket (required)

Example:
  s3v bucket get --name my-vector-bucket
EOF
}

# bucket delete 帮助信息
show_bucket_delete_help() {
  cat <<EOF
Usage: s3v bucket delete --name <bucket-name>

Delete a vector bucket.

Parameters:
  --name <bucket-name>    Name of the vector bucket to delete (required)

Example:
  s3v bucket delete --name my-vector-bucket
EOF
}

# cmd_bucket_create(name): 创建向量桶
cmd_bucket_create() {
  local name=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --name)
        name="$2"
        shift 2
        ;;
      --help|-h)
        show_bucket_create_help
        return 0
        ;;
      *)
        print_error "Unknown option: $1"
        show_bucket_create_help >&2
        return 1
        ;;
    esac
  done

  validate_required "s3v bucket create --name <bucket-name>" \
    "--name" "$name" || return 1
  body=$(jq -n --arg name "$name" '{"vectorBucketName": $name}')

  local response
  response=$(api_call "POST" "/CreateVectorBucket" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local bucket_arn
    bucket_arn=$(echo "$response" | jq -r '.vectorBucketArn // empty')

    echo "Vector Bucket: ${name}"
    [[ -n "$bucket_arn" ]] && echo "  ARN: ${bucket_arn}"
  fi
}

# cmd_bucket_list(): 列出所有向量桶
cmd_bucket_list() {
  local max_results="" next_token="" prefix="" fetch_all="false"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --max-results) max_results="$2"; shift 2 ;;
      --next-token) next_token="$2"; shift 2 ;;
      --prefix) prefix="$2"; shift 2 ;;
      --all) fetch_all="true"; shift ;;
      --help|-h) show_bucket_list_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_bucket_list_help >&2
        return 1
        ;;
    esac
  done

  if [[ "$fetch_all" == "true" && -n "$next_token" ]]; then
    print_error "--all and --next-token are mutually exclusive."
    return 1
  fi

  local header_printed="false"

  while true; do
    local body='{}'
    [[ -n "$max_results" ]] && body=$(echo "$body" | jq --argjson v "$max_results" '. + {maxResults: $v}')
    [[ -n "$next_token" ]]  && body=$(echo "$body" | jq --arg v "$next_token" '. + {nextToken: $v}')
    [[ -n "$prefix" ]]      && body=$(echo "$body" | jq --arg v "$prefix" '. + {prefix: $v}')

    local response
    response=$(api_call "POST" "/ListVectorBuckets" "$body")

    if [[ "$S3V_OUTPUT" == "json" ]]; then
      echo "$response" | jq '.vectorBuckets // []' | jq '.[]'
    else
      local count
      count=$(echo "$response" | jq '.vectorBuckets | length')
      if [[ "$count" -gt 0 ]]; then
        if [[ "$header_printed" == "false" ]]; then
          echo "Vector Buckets:"
          header_printed="true"
        fi
        echo "$response" | jq -r '.vectorBuckets[] | "  - \(.vectorBucketName)\n    Created: \(.creationTime // "N/A")\n    BucketArn: \(.vectorBucketArn // "N/A")"'
      fi
    fi

    if [[ "$fetch_all" == "true" ]]; then
      next_token=$(echo "$response" | jq -r '.nextToken // empty')
      [[ -z "$next_token" ]] && break
    else
      break
    fi
  done

  if [[ "$header_printed" == "false" && "$S3V_OUTPUT" != "json" ]]; then
    echo "No vector buckets found."
  fi
}

# cmd_bucket_get(name): 获取向量桶详情
cmd_bucket_get() {
  local name=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --name)
        name="$2"
        shift 2
        ;;
      --help|-h)
        show_bucket_get_help
        return 0
        ;;
      *)
        print_error "Unknown option: $1"
        show_bucket_get_help >&2
        return 1
        ;;
    esac
  done

  validate_required "s3v bucket get --name <bucket-name>" \
    "--name" "$name" || return 1

  local body
  body=$(jq -n --arg name "$name" '{"vectorBucketName": $name}')

  local response
  response=$(api_call "POST" "/GetVectorBucket" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local bucket_name bucket_arn creation_time
    bucket_name=$(echo "$response" | jq -r '.vectorBucket.vectorBucketName // empty')
    bucket_arn=$(echo "$response" | jq -r '.vectorBucket.vectorBucketArn // empty')
    creation_time=$(echo "$response" | jq -r '.vectorBucket.creationTime // empty')

    echo "Vector Bucket: ${bucket_name}"
    [[ -n "$bucket_arn" ]] && echo "  ARN: ${bucket_arn}"
    [[ -n "$creation_time" ]] && echo "  Created: ${creation_time}"
  fi
}

# cmd_bucket_delete(name): 删除向量桶
cmd_bucket_delete() {
  local name=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --name)
        name="$2"
        shift 2
        ;;
      --help|-h)
        show_bucket_delete_help
        return 0
        ;;
      *)
        print_error "Unknown option: $1"
        show_bucket_delete_help >&2
        return 1
        ;;
    esac
  done

  validate_required "s3v bucket delete --name <bucket-name>" \
    "--name" "$name" || return 1

  confirm_action "Delete vector bucket '${name}'?" || { echo "Aborted."; return 1; }

  local body
  body=$(jq -n --arg name "$name" '{"vectorBucketName": $name}')

  local response
  api_call "POST" "/DeleteVectorBucket" "$body" > /dev/null

  echo "Vector bucket '${name}' deleted successfully."
}

# cmd_bucket_count(): 统计向量桶数量
cmd_bucket_count() {
  if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    echo "Usage: s3v bucket count"; echo; echo "Count total vector buckets in the current account."
    return 0
  fi

  local total=0 next_token=""
  while true; do
    local body='{}'
    [[ -n "$next_token" ]] && body=$(echo "$body" | jq --arg v "$next_token" '. + {nextToken: $v}')
    local response
    response=$(api_call "POST" "/ListVectorBuckets" "$body")
    total=$(( total + $(echo "$response" | jq '.vectorBuckets | length') ))
    next_token=$(echo "$response" | jq -r '.nextToken // empty')
    [[ -z "$next_token" ]] && break
  done

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    jq -n --argjson count "$total" '{count: $count}'
  else
    echo "$total"
  fi
}

# cmd_bucket(): bucket 子命令入口，解析 action 并路由
cmd_bucket() {
  if [[ $# -eq 0 ]] || [[ "$1" == "--help" ]] || [[ "$1" == "-h" ]]; then
    show_bucket_help
    return 0
  fi

  local action="$1"
  shift

  case "$action" in
    create)
      cmd_bucket_create "$@"
      ;;
    list)
      cmd_bucket_list "$@"
      ;;
    get)
      cmd_bucket_get "$@"
      ;;
    delete)
      cmd_bucket_delete "$@"
      ;;
    count)
      cmd_bucket_count "$@"
      ;;
    *)
      print_error "Unknown bucket action: ${action}"
      echo "" >&2
      show_bucket_help >&2
      return 1
      ;;
  esac
}
