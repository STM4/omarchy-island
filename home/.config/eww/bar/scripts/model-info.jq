(.model_info // {}) as $m
| def f(s): ($m | to_entries | map(select(.key | endswith(s))) | .[0].value // 0) | if type == "array" then (add / length) else . end;
{caps: (.capabilities // []), layers: f(".block_count"), kvHeads: f(".attention.head_count_kv"), heads: f(".attention.head_count"),
 emb: f(".embedding_length"), keyLen: f(".attention.key_length"), ctxMax: f(".context_length")}
