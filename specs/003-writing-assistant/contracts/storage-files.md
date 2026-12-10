# Storage Contract: Writing assistant files

Both files live in `~/Library/Application Support/TransTools/Writing/`. The folder is added
to `BackupEngine.items`, so backups and restores include it. Fields are defined in
[../data-model.md](../data-model.md). JSON uses `JSONEncoder` defaults (dates are seconds
since 2001-01-01, as a Double).

**Rules for both files**:
- Written atomically. Never sent over the network.
- Readers tolerate unknown fields and missing optional fields.
- A file that cannot be decoded is renamed `<name>.broken-<timestamp>.json` and kept; the
  app starts with defaults and shows "Không đọc được dữ liệu trợ lý viết, đã giữ bản sao".
- A `version` other than 1 is treated as unreadable (same rule), never overwritten.
- Checked text is never written to either file (FR-024).

| File | Content | Bound |
|------|---------|-------|
| `writing-v1.json` | `{"version":1,"dictionary":[String],"excludedApps":[ExcludedApp]}` | 2,000 words; apps unbounded (user-made) |
| `mistakes-v1.json` | `{"version":1,"patterns":[MistakePattern]}` | 200 patterns × 3 examples; pruned after 90 days unseen |

**Deleting**: "Xóa lịch sử lỗi" moves `mistakes-v1.json` to the Trash and writes an empty
`{"version":1,"patterns":[]}`. Removing a dictionary word or an excluded app edits
`writing-v1.json` in place (user-chosen, single item).

**Examples**

```json
{"version":1,"dictionary":["TransTools","Chip Chip","kubectl"],
 "excludedApps":[{"bundleId":"com.apple.keychainaccess","name":"Keychain Access"}]}
```

```json
{"version":1,"patterns":[{"ruleId":"subject-verb-agreement","kind":"grammar",
 "title":"Chia động từ ngôi thứ ba","count":3,
 "examples":["She doesn't know the answer."],
 "explanation":"Chủ ngữ ngôi thứ ba số ít (she) đi với \"doesn't\" và động từ nguyên mẫu.",
 "lastSeen":787000000}]}
```
