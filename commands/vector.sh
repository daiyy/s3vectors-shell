#!/usr/bin/env bash
# commands/vector.sh - vector 子命令实现

# 顶层 vector 帮助信息
show_vector_help() {
  cat <<EOF
Usage: s3v vector <action> [options]

Actions:
  put       Put a vector into an index
  put-batch Put vectors batch into an index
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
Optional Parameters:
  --metadata <metadata-json>   Metadata as JSON object

Example:
  s3v vector put --bucket my-bucket --index my-index --key doc-001 --data '[0.1,0.2,0.3]' --metadata '{"title":"example"}'
EOF
}

# vector put-batch 帮助信息
show_vector_put_batch_help() {
  cat <<EOF
Usage: s3v vector put-batch --bucket <bucket-name> --index <index-name> [--file <json-file>]

Put vectors from json file or stdin into an index.

Parameters:
  --bucket <bucket-name>       Name of the vector bucket (required)
  --index <index-name>         Name of the vector index (required)
Optional Parameters:
  --file <json-file>           Vectors array in json format
Vectors format:
[ 
  { 
    "data": { ... },
    "key": "string",
    "metadata": JSON value
  }
]

Example:
  cat vectors.json | s3v vector put-batch --bucket my-bucket --index my-index
   --- or ---   
  s3v vector put-batch --bucket my-bucket --index my-index --file vectors.json
EOF
}

# vector get 帮助信息
show_vector_get_help() {
  cat <<EOF
Usage: s3v vector get --bucket <bucket-name> --index <index-name> --keys <keys>

Get a vector from an index.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)
  --index <index-name>      Name of the vector index (required)
  --keys <keys>             Vector keys identifier delimited by comma (required)
Optional Parameters:
  --return-data             Include vector data of each vector in response
  --return-metadata         Include metadata associated of each vector in response

Example:
  s3v vector get --bucket my-bucket --index my-index --keys doc-001,doc-002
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
  --keys <keys>             Vector keys identifier delimited by comma (required)

Example:
  s3v vector delete --bucket my-bucket --index my-index --keys doc-001,doc-002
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
Optional Parameters:
  --max-results <max-results>    The maximum number of items to be returned in the response
  --next-token <next-token>      The previous pagination token
  --return-data                  Include vector data of each vector in response
  --return-metadata              Include metadata associated of each vector in response
  --segment-count <seg-count>    Total number of vector segments of parallel ListVectors operation
                                   Minimum value of 1. Maximum value of 16.
  --segment-index <seg-index>    Index of the segment for current request of parallel ListVectors operation
                                   Minimum value of 0. Maximum value of 15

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
  body=$(jq -n \
    --arg bucket "$bucket" \
    --arg index "$index" \
    --arg key "$key" \
    --argjson data "$data" \
    --argjson meta "${metadata:-null}" \
    '{vectorBucketName:$bucket,indexName:$index,vectors:[{key:$key,data:{float32:$data}} + (if $meta != null then {metadata:$meta} else {} end)]}')

  local response
  response=$(api_call "POST" "/PutVectors" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    echo "Vector '${key}' put successfully into index '${index}'."
  fi
}

# cmd_vector_put_batch(): 批量写入向量
cmd_vector_put_batch() {
  local bucket="" index="" json_file=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --file) json_file="$2"; shift 2 ;;
      --help|-h) show_vector_put_batch_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_vector_put_batch_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v vector put-batch --bucket <bucket-name> --index <index-name> [--file <json-file> | stdin]" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v vector put-batch --bucket <bucket-name> --index <index-name> [--file <json-file> | stdin]" >&2
    return 1
  fi

  local vectors
  if [[ -n "$json_file" && -f "$json_file" ]]; then
    vectors=$(cat "$json_file")
  elif [[ ! -t 0 ]]; then
    vectors=$(cat)
  else
    echo "Usage: s3v vector put-batch --bucket <bucket-name> --index <index-name> [--file <json-file> | stdin]" >&2
    return 1
  fi
  local body
  body=$(jq -n \
    --arg bucket "$bucket" \
    --arg index "$index" \
    --argjson vectors "$vectors" \
    '{vectorBucketName:$bucket,indexName:$index,vectors:$vectors}')

  local response
  response=$(api_call "POST" "/PutVectors" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    echo "Vectors put successfully into index '${index}'."
  fi
}

# cmd_vector_get(): 获取向量
cmd_vector_get() {
  local bucket="" index="" keys=""
  # optional
  local return_data="" return_metadata=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --keys) keys="$2"; shift 2 ;;
      --return-data)
        if [[ -z "${2+x}" || "$2" == --* ]]; then # last params or flag style params
	  return_data=true; shift 1
        elif [[ -n "$2" && "$2" == "true" ]]; then
	  return_data=true; shift 2
        elif [[ -n "$2" && "$2" == "false" ]]; then
	  shift 2
	else
          print_error "Unknown option: --return-data $2"
          echo "Usage: s3v vector get --bucket <bucket-name> --index <index-name> --keys <keys> --return-data [true | false]" >&2
	  return 1
	fi
	;;
      --return-metadata)
        if [[ -z "${2+x}" || "$2" == --* ]]; then # last params or flag style params
	  return_metadata=true; shift 1
        elif [[ -n "$2" && "$2" == "true" ]]; then
	  return_metadata=true; shift 2
        elif [[ -n "$2" && "$2" == "false" ]]; then
	  shift 2
	else
          print_error "Unknown option: --return-metadata $2"
          echo "Usage: s3v vector get --bucket <bucket-name> --index <index-name> --keys <keys> --return-metadata [true | false]" >&2
	  return 1
	fi
	;;
      --help|-h) show_vector_get_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_vector_get_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v vector get --bucket <bucket-name> --index <index-name> --keys <keys>" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v vector get --bucket <bucket-name> --index <index-name> --keys <keys>" >&2
    return 1
  fi
  if ! validate_required_args "--keys" "$keys"; then
    echo "Usage: s3v vector get --bucket <bucket-name> --index <index-name> --keys <keys>" >&2
    return 1
  fi

  local keys_array
  keys_array=$(echo "$keys" | jq -R 'split(",")')

  local body
  body=$(jq -n \
    --arg bucket "$bucket" \
    --arg index "$index" \
    --argjson keys "$keys_array" \
    '{vectorBucketName:$bucket,indexName:$index,keys:$keys}')
  [[ -n "$return_data" ]]      && body=$(echo "$body" | jq '. + {returnData: true}')
  [[ -n "$return_metadata" ]]  && body=$(echo "$body" | jq '. + {returnMetadata: true}')

  local response
  response=$(api_call "POST" "/GetVectors" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local count=$(echo "$response" | jq -r '.vectors | length')
    if [[ "$count" -eq 0 ]]; then
      echo "No vectors found."
      return 0
    fi

    echo "Get ${count} Vectors:"
    local i
    for ((i = 0; i < count; i++)); do
      local vec_key vec_data vec_metadata
      vec_key=$(echo "$response" | jq -r ".vectors[$i].key // empty")
      vec_data=$(echo "$response" | jq -r ".vectors[$i].data.float32 // empty")
      vec_metadata=$(echo "$response" | jq -r ".vectors[$i].metadata // empty")

      echo "Vector: ${vec_key}"
      [[ -n "$vec_data" ]] && echo "  Data: ${vec_data}"
      if [[ -n "$vec_metadata" && "$vec_metadata" != "null" ]]; then
        echo "  Metadata: ${vec_metadata}"
      fi
    done
  fi
}

# cmd_vector_delete(): 删除向量
cmd_vector_delete() {
  local bucket="" index="" keys=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --keys) keys="$2"; shift 2 ;;
      --help|-h) show_vector_delete_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_vector_delete_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v vector delete --bucket <bucket-name> --index <index-name> --keys <keys>" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v vector delete --bucket <bucket-name> --index <index-name> --keys <keys>" >&2
    return 1
  fi
  if ! validate_required_args "--keys" "$keys"; then
    echo "Usage: s3v vector delete --bucket <bucket-name> --index <index-name> --keys <keys>" >&2
    return 1
  fi

  local keys_array
  keys_array=$(echo "$keys" | jq -R 'split(",")')

  local body
  body=$(jq -n \
    --arg bucket "$bucket" \
    --arg index "$index" \
    --argjson keys "$keys_array" \
    '{vectorBucketName:$bucket,indexName:$index,keys:$keys}')

  api_call "POST" "/DeleteVectors" "$body" > /dev/null

  echo "Vector '${keys}' deleted successfully from index '${index}'."
}

# cmd_vector_list(): 列出向量
cmd_vector_list() {
  local bucket="" index=""
  # optional
  local max_results="" next_token="" return_data="" return_metadata="" segment_count="" segment_index=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --max-results) max_results="$2"; shift 2 ;;
      --next-token) next_token="$2"; shift 2 ;;
      --return-data)
        if [[ -z "${2+x}" || "$2" == --* ]]; then # last params or flag style params
	  return_data=true; shift 1
        elif [[ -n "$2" && "$2" == "true" ]]; then
	  return_data=true; shift 2
        elif [[ -n "$2" && "$2" == "false" ]]; then
	  shift 2
	else
          print_error "Unknown option: --return-data $2"
          echo "Usage: s3v vector list --bucket <bucket-name> --index <index-name> --return-data [true | false]" >&2
	  return 1
	fi
	;;
      --return-metadata)
        if [[ -z "${2+x}" || "$2" == --* ]]; then # last params or flag style params
	  return_metadata=true; shift 1
        elif [[ -n "$2" && "$2" == "true" ]]; then
	  return_metadata=true; shift 2
        elif [[ -n "$2" && "$2" == "false" ]]; then
	  shift 2
	else
          print_error "Unknown option: --return-metadata $2"
          echo "Usage: s3v vector list --bucket <bucket-name> --index <index-name> --return-metadata [true | false]" >&2
	  return 1
	fi
	;;
      --segment-count) segment_count="$2"; shift 2 ;;
      --segment-index) segment_index="$2"; shift 2 ;;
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

  local body
  body=$(jq -n --arg bucket "$bucket" --arg index "$index" '{vectorBucketName:$bucket,indexName:$index}')
  [[ -n "$max_results" ]]      && body=$(echo "$body" | jq --argjson v "$max_results" '. + {maxResults: $v}')
  [[ -n "$next_token" ]]       && body=$(echo "$body" | jq --arg v "$next_token" '. + {nextToken: $v}')
  [[ -n "$return_data" ]]      && body=$(echo "$body" | jq '. + {returnData: true}')
  [[ -n "$return_metadata" ]]  && body=$(echo "$body" | jq '. + {returnMetadata: true}')
  [[ -n "$segment_count" ]]    && body=$(echo "$body" | jq --argjson v "$segment_count" '. + {segmentCount: $v}')
  [[ -n "$segment_index" ]]    && body=$(echo "$body" | jq --argjson v "$segment_index" '. + {segmentIndex: $v}')

  local response
  response=$(api_call "POST" "/ListVectors" "$body")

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
    put-batch) cmd_vector_put_batch "$@" ;;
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
