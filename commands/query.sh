#!/usr/bin/env bash
# commands/query.sh - query 子命令实现

# query 帮助信息
show_query_help() {
  cat <<EOF
Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json> [--top-k <n>]

Query vectors by similarity.

Parameters:
  --bucket <bucket-name>    Name of the vector bucket (required)
  --index <index-name>      Name of the vector index (required)
  --vector <vector-json>    Query vector data as JSON array (required)
  --top-k <n>               Number of results to return (required)
Optional Parameters:
  --filter <filter-json>    Metadata filter expression in json
  --return-data             Include vector data of each vector in response
  --return-metadata         Include metadata associated of each vector in response
Metadata Filtering: 
  See: https://docs.aws.amazon.com/AmazonS3/latest/userguide/s3-vectors-metadata-filtering.html

Example:
  s3v query --bucket my-bucket --index my-index --vector '[0.1,0.2,0.3]' --top-k 5
EOF
}

# cmd_query(): 执行向量相似度查询
cmd_query() {
  if [[ $# -eq 0 ]] || [[ "$1" == "--help" ]] || [[ "$1" == "-h" ]]; then
    show_query_help
    return 0
  fi

  local bucket="" index="" vector="" top_k=""
  # optional
  local filter="" return_data="" return_metadata=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --vector) vector="$2"; shift 2 ;;
      --top-k) top_k="$2"; shift 2 ;;
      --filter) filter="$2"; shift 2 ;;
      --return-data)
        if [[ -z "${2+x}" || "$2" == --* ]]; then # last params or flag style params
	  return_data=true; shift 1
        elif [[ -n "$2" && "$2" == "true" ]]; then
	  return_data=true; shift 2
        elif [[ -n "$2" && "$2" == "false" ]]; then
	  shift 2
	else
          print_error "Unknown option: --return-data $2"
          echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json> --top-k <n> --return-data [true | false]" >&2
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
          echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json> --top-k <n> --return-metadata [true | false]" >&2
	  return 1
	fi
	;;
      --help|-h) show_query_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_query_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json> --top-k <n>" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json> --top-k <n>" >&2
    return 1
  fi
  if ! validate_required_args "--vector" "$vector"; then
    echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json> --top-k <n>" >&2
    return 1
  fi
  if ! validate_required_args "--top-k" "$top_k"; then
    echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json> --top-k <n>" >&2
    return 1
  fi

  local body
  body=$(jq -n \
    --arg bucket "$bucket" \
    --arg index "$index" \
    --argjson vector "$vector" \
    --argjson topk "$top_k" \
    '{vectorBucketName:$bucket,indexName:$index,queryVector:{float32:$vector},topK:$topk}')
  [[ -n "$filter" ]]           && body=$(echo "$body" | jq --argjson v "$filter" '. + {filter: $v}')
  [[ -n "$return_data" ]]      && body=$(echo "$body" | jq '. + {returnData: true}')
  [[ -n "$return_metadata" ]]  && body=$(echo "$body" | jq '. + {returnMetadata: true}')

  local response
  response=$(api_call "POST" "/QueryVectors" "$body")

  if [[ "$S3V_OUTPUT" == "json" ]]; then
    format_output "$response"
  else
    local count
    count=$(echo "$response" | jq -r '.vectors | length')

    if [[ "$count" -eq 0 ]]; then
      echo "No matching vectors found."
      return 0
    fi

    echo "Query Results (${count} matches):"
    local i
    for ((i = 0; i < count; i++)); do
      local vec_key vec_distance vec_metadata
      vec_key=$(echo "$response" | jq -r ".vectors[$i].key")
      vec_distance=$(echo "$response" | jq -r ".vectors[$i].distance")
      vec_metadata=$(echo "$response" | jq -r ".vectors[$i].metadata // empty")

      echo "  - Key: ${vec_key}"
      echo "    Distance: ${vec_distance}"
      if [[ -n "$vec_metadata" && "$vec_metadata" != "null" ]]; then
        echo "    Metadata: ${vec_metadata}"
      fi
    done
  fi
}
