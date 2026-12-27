-- Go keywords source for blink.cmp.
-- gopls only returns keywords in matching statement contexts, so this keeps
-- the full Go keyword list available whenever completion is triggered.

local keywords = {
	"break",
	"case",
	"chan",
	"const",
	"continue",
	"default",
	"defer",
	"else",
	"fallthrough",
	"for",
	"func",
	"go",
	"goto",
	"if",
	"import",
	"interface",
	"map",
	"package",
	"range",
	"return",
	"select",
	"struct",
	"switch",
	"type",
	"var",
}

local source = {}

function source.new()
	return setmetatable({}, { __index = source })
end

function source:enabled()
	return vim.bo.filetype == "go"
end

function source:get_completions(_, callback)
	local keyword_kind = require("blink.cmp.types").CompletionItemKind.Keyword
	local items = {}
	for i, keyword in ipairs(keywords) do
		items[i] = { label = keyword, kind = keyword_kind }
	end
	callback({
		is_incomplete_forward = false,
		is_incomplete_backward = false,
		items = items,
	})
end

return source
