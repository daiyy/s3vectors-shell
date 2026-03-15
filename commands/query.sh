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
  --top-k <n>               Number of results to return (default: 10)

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

  local bucket="" index="" vector="" top_k="10"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --bucket) bucket="$2"; shift 2 ;;
      --index) index="$2"; shift 2 ;;
      --vector) vector="$2"; shift 2 ;;
      --top-k) top_k="$2"; shift 2 ;;
      --help|-h) show_query_help; return 0 ;;
      *)
        print_error "Unknown option: $1"
        show_query_help >&2
        return 1
        ;;
    esac
  done

  if ! validate_required_args "--bucket" "$bucket"; then
    echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json>" >&2
    return 1
  fi
  if ! validate_required_args "--index" "$index"; then
    echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json>" >&2
    return 1
  fi
  if ! validate_required_args "--vector" "$vector"; then
    echo "Usage: s3v query --bucket <bucket-name> --index <index-name> --vector <vector-json>" >&2
    return 1
  fi

  local body
  body=$(jq -n --argjson v "$vector" --argjson k "$top_k" \
    '{"queryVector":{"float32":$v},"topK":$k}')

  local response
  response=$(api_call "POST" "/buckets/${bucket}/indexes/${index}/query" "$body")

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
      local vec_key vec_score vec_metadata
      vec_key=$(echo "$response" | jq -r ".vectors[$i].key")
      vec_score=$(echo "$response" | jq -r ".vectors[$i].score")
      vec_metadata=$(echo "$response" | jq -r ".vectors[$i].metadata // empty")

      echo "  - Key: ${vec_key}"
      echo "    Score: ${vec_score}"
      if [[ -n "$vec_metadata" && "$vec_metadata" != "null" ]]; then
        echo "    Metadata: ${vec_metadata}"
      fi
    done
  fi
}
