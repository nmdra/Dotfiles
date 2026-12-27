-- Neovim configuration
-- Requires Neovim 0.13+ (vim.pack, vim.hl.hl_op) and a patched Nerd Font for icons.

------------------------------------------------------------------------
-- Bootstrap / leader
------------------------------------------------------------------------

-- Cache compiled Lua modules under stdpath("cache")/luac for faster startup.
vim.loader.enable()

vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- Keep legacy netrw disabled; Neovim's built-in dir.lua handles directories.
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1

------------------------------------------------------------------------
-- Options
------------------------------------------------------------------------

local opt = vim.opt

opt.termguicolors = true
opt.number = true
opt.relativenumber = true
opt.numberwidth = 4
opt.cursorline = true
opt.signcolumn = "yes"
opt.colorcolumn = "100"
opt.wrap = false
opt.linebreak = true
opt.breakindent = true
opt.splitkeep = "screen"
opt.scrolloff = 8
opt.sidescrolloff = 8

opt.tabstop = 2
opt.shiftwidth = 2
opt.softtabstop = 2
opt.expandtab = true
opt.autoindent = true
opt.smartindent = true

opt.ignorecase = true
opt.smartcase = true
opt.hlsearch = true
opt.incsearch = true

opt.splitright = true
opt.splitbelow = true
opt.mouse = "a"
opt.clipboard = "unnamedplus"
opt.path:append("**")

opt.showmode = false
opt.laststatus = 2
opt.completeopt = { "menu", "menuone", "noselect", "popup" }
opt.pumheight = 10
opt.pumblend = 10
opt.winborder = "rounded"
opt.conceallevel = 2 -- Render Markdown emphasis/links more compactly.
opt.concealcursor = ""
opt.synmaxcol = 300
opt.fillchars = { eob = " " }
opt.list = true
opt.listchars = {
	tab = "» ",
	trail = "·",
	nbsp = "␣",
	extends = "›",
	precedes = "‹",
}
opt.inccommand = "split"
opt.confirm = true

opt.backup = false
opt.writebackup = false
opt.swapfile = false
opt.undofile = true
opt.updatetime = 250
opt.timeout = true
opt.timeoutlen = 500
opt.ttimeoutlen = 50

-- Put persistent undo files in Neovim's state directory.
local undo_dir = vim.fn.stdpath("state") .. "/undo"
vim.fn.mkdir(undo_dir, "p")
opt.undodir = undo_dir

------------------------------------------------------------------------
-- Keymap helper and common mappings
------------------------------------------------------------------------

local map = vim.keymap.set

map("n", "<Esc>", "<cmd>nohlsearch<CR>", { desc = "Clear search highlight" })
map("n", "<leader>w", "<cmd>write<CR>", { desc = "Save file" })
map("n", "<leader>q", "<cmd>quit<CR>", { desc = "Quit window" })
map("n", "<leader>Q", "<cmd>qa<CR>", { desc = "Quit Neovim" })
map("n", "<leader>e", function()
	vim.cmd("topleft vsplit .")
	vim.cmd("vertical resize 32")
	vim.wo.winfixwidth = true
end, { desc = "Open current directory in left sidebar" })
map("n", "<leader>E", function()
	require("nvim.dir")._open_parent()
end, { desc = "Open parent directory / reveal current file" })
map("n", "<leader>uw", function()
	local wrap = not vim.wo.wrap
	vim.wo.wrap = wrap
	vim.wo.linebreak = wrap
	vim.notify("Line wrap " .. (wrap and "enabled" or "disabled"))
end, { desc = "Toggle line wrap" })
map("n", "<leader>ul", function()
	vim.wo.list = not vim.wo.list
	vim.notify("Invisible characters " .. (vim.wo.list and "enabled" or "disabled"))
end, { desc = "Toggle invisible characters" })

------------------------------------------------------------------------
-- Plugins (built-in vim.pack)
------------------------------------------------------------------------

vim.pack.add({
	{ src = "https://github.com/catppuccin/nvim", name = "catppuccin" },
	{ src = "https://github.com/echasnovski/mini.nvim", name = "mini.nvim" },
	{ src = "https://github.com/nvim-lualine/lualine.nvim", name = "lualine.nvim" },
	{ src = "https://github.com/ibhagwan/fzf-lua", name = "fzf-lua" },
	{
		src = "https://github.com/nvim-treesitter/nvim-treesitter",
		name = "nvim-treesitter",
		version = "main",
	},
	{ src = "https://github.com/neovim/nvim-lspconfig", name = "nvim-lspconfig" },
	{
		src = "https://github.com/saghen/blink.cmp",
		name = "blink.cmp",
		version = vim.version.range("1.*"), -- Pin to the stable v1 release line.
	},
	{ src = "https://github.com/mason-org/mason.nvim", name = "mason.nvim" },
	{
		src = "https://github.com/mason-org/mason-lspconfig.nvim",
		name = "mason-lspconfig.nvim",
	},
	{
		src = "https://github.com/WhoIsSethDaniel/mason-tool-installer.nvim",
		name = "mason-tool-installer.nvim",
	},
})

------------------------------------------------------------------------
-- Colorscheme
------------------------------------------------------------------------

require("catppuccin").setup({
	flavour = "mocha",
	integrations = {
		mini = {
			enabled = true,
			indentscope_color = "lavender",
		},
	},
})
vim.cmd.colorscheme("catppuccin-nvim")

------------------------------------------------------------------------
-- Autocommands
------------------------------------------------------------------------

local augroup = vim.api.nvim_create_augroup("UserConfig", { clear = true })

-- Keep splits evenly sized when the terminal is resized.
vim.api.nvim_create_autocmd("VimResized", {
	group = augroup,
	desc = "Equalize splits on resize",
	callback = function()
		vim.cmd("tabdo wincmd =")
	end,
})

-- Highlight yanked text.
vim.api.nvim_create_autocmd("TextYankPost", {
	group = augroup,
	desc = "Highlight yanked text",
	callback = function()
		vim.hl.hl_op({ higroup = "IncSearch", timeout = 200 })
	end,
})

-- Restore the last cursor position when reopening a file.
vim.api.nvim_create_autocmd("BufReadPost", {
	group = augroup,
	desc = "Restore last cursor position",
	callback = function(args)
		if vim.wo.diff or vim.bo[args.buf].buftype ~= "" then
			return
		end

		local pos = vim.api.nvim_buf_get_mark(args.buf, '"')
		local row, col = pos[1], pos[2]
		local line_count = vim.api.nvim_buf_line_count(args.buf)
		if row < 1 or row > line_count then
			return
		end

		local line = vim.api.nvim_buf_get_lines(args.buf, row - 1, row, false)[1] or ""
		col = math.min(col, #line)
		pcall(vim.api.nvim_win_set_cursor, 0, { row, col })
	end,
})

------------------------------------------------------------------------
-- Tree-sitter (current nvim-treesitter main API)
------------------------------------------------------------------------

local treesitter = require("nvim-treesitter")

treesitter.setup({})
treesitter.install({
	"bash",
	"c",
	"css",
	"dockerfile",
	"go",
	"html",
	"javascript",
	"json",
	"lua",
	"markdown",
	"markdown_inline",
	"python",
	"tsx",
	"typescript",
	"vim",
	"vimdoc",
	"yaml",
})

-- Parser installation is asynchronous. pcall() keeps unsupported filetypes
-- and parsers that are still installing from interrupting buffer loading.
vim.api.nvim_create_autocmd("FileType", {
	group = augroup,
	desc = "Enable Tree-sitter highlighting",
	callback = function(args)
		if vim.treesitter.highlighter.active[args.buf] then
			return
		end
		pcall(vim.treesitter.start, args.buf)
	end,
})

-- Refresh parsers after updating nvim-treesitter itself.
vim.api.nvim_create_autocmd("PackChanged", {
	group = augroup,
	desc = "Update Tree-sitter parsers when nvim-treesitter changes",
	callback = function(args)
		local data = args.data or {}
		local spec = data.spec or {}
		if spec.name == "nvim-treesitter" and data.kind == "update" then
			vim.schedule(function()
				pcall(vim.cmd, "TSUpdate")
			end)
		end
	end,
})

------------------------------------------------------------------------
-- Mini.nvim modules
------------------------------------------------------------------------

require("mini.ai").setup({ n_lines = 500 })
require("mini.comment").setup() -- Tree-sitter-aware; no ts_context_commentstring needed.
require("mini.move").setup()
require("mini.surround").setup()
require("mini.cursorword").setup({ delay = 300 })
require("mini.indentscope").setup({
	symbol = "│",
	options = { try_as_border = true, border = "both" },
})
require("mini.pairs").setup()
require("mini.trailspace").setup()
require("mini.bufremove").setup()
require("mini.notify").setup()
local MiniIcons = require("mini.icons")
MiniIcons.setup()

-- Highlight hex color codes inline with their actual color.
local MiniHipatterns = require("mini.hipatterns")
MiniHipatterns.setup({
	highlighters = {
		hex_color = MiniHipatterns.gen_highlighter.hex_color(),
	},
})

-- Provide nvim-web-devicons compatibility for plugins such as fzf-lua.
MiniIcons.mock_nvim_web_devicons()

-- Start screen shown when Neovim is opened without file arguments.
local MiniStarter = require("mini.starter")
MiniStarter.setup({
	content_hooks = {
		MiniStarter.gen_hook.adding_bullet(),
		MiniStarter.gen_hook.indexing("all", { "Builtin actions" }),
		MiniStarter.gen_hook.aligning("center", "center"),
	},
})

map("n", "<leader>bd", function()
	require("mini.bufremove").delete(0, false)
end, { desc = "Delete buffer" })
map("n", "<leader>bD", function()
	require("mini.bufremove").delete(0, true)
end, { desc = "Force delete buffer" })
map("n", "<leader>ct", function()
	MiniTrailspace.trim()
end, { desc = "Trim trailing whitespace" })

------------------------------------------------------------------------
-- Mini.clue (which-key-like hints, without another plugin)
------------------------------------------------------------------------

local MiniClue = require("mini.clue")
MiniClue.setup({
	triggers = {
		{ mode = { "n", "x" }, keys = "<Leader>" },
		{ mode = { "n", "x" }, keys = "g" },
		{ mode = "n", keys = "[" },
		{ mode = "n", keys = "]" },
		{ mode = { "n", "x" }, keys = "'" },
		{ mode = { "n", "x" }, keys = "`" },
		{ mode = { "n", "x" }, keys = '"' },
		{ mode = { "i", "c" }, keys = "<C-r>" },
		{ mode = "n", keys = "<C-w>" },
		{ mode = { "n", "x" }, keys = "z" },
		{ mode = "i", keys = "<C-x>" },
	},
	clues = {
		MiniClue.gen_clues.square_brackets(),
		MiniClue.gen_clues.builtin_completion(),
		MiniClue.gen_clues.g(),
		MiniClue.gen_clues.marks(),
		MiniClue.gen_clues.registers(),
		MiniClue.gen_clues.windows(),
		MiniClue.gen_clues.z(),
		{ mode = { "n", "x" }, keys = "<Leader>b", desc = "+buffers" },
		{ mode = { "n", "x" }, keys = "<Leader>c", desc = "+code / comments" },
		{ mode = { "n", "x" }, keys = "<Leader>d", desc = "+diagnostics" },
		{ mode = { "n", "x" }, keys = "<Leader>f", desc = "+find" },
		{ mode = { "n", "x" }, keys = "<Leader>g", desc = "+git" },
		{ mode = { "n", "x" }, keys = "<Leader>h", desc = "+hunks" },
		{ mode = { "n", "x" }, keys = "<Leader>u", desc = "+ui / toggles" },
	},
	window = {
		delay = 300,
		config = { width = "auto" },
	},
})

------------------------------------------------------------------------
-- Mini.diff + Mini.git
------------------------------------------------------------------------

local MiniDiff = require("mini.diff")
local MiniGit = require("mini.git")

MiniDiff.setup({
	source = MiniDiff.gen_source.git(),
	view = {
		style = "sign",
		signs = { add = "▎", change = "▎", delete = "▎" },
	},
})
MiniGit.setup()

-- mini.diff already provides buffer-local [h, ]h, and gh (apply hunk).
map("n", "<leader>hp", MiniDiff.toggle_overlay, { desc = "Toggle diff overlay" })
map("n", "<leader>hb", MiniGit.show_at_cursor, { desc = "Git blame / history at cursor" })

------------------------------------------------------------------------
-- Fzf-lua
------------------------------------------------------------------------

-- fzf-lua is loaded on first use to keep startup fast. It also backs
-- vim.ui.select() (builtin :browse, :tselect, z=, etc. in Nvim 0.13).
local fzf_configured = false
local function setup_fzf()
	local fz = require("fzf-lua")
	if not fzf_configured then
		-- Hide media, archive, image, and document binaries from the file picker.
		local ignored_extensions = {
			-- video / audio
			"mp4", "mkv", "avi", "mov", "wmv", "webm", "flv", "m4v", "mpg", "mpeg", "3gp",
			"mp3", "flac", "wav", "ogg", "m4a", "aac", "opus", "wma",
			-- comics / archives
			"cbr", "cbz", "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "zst",
			-- images / documents
			"png", "jpg", "jpeg", "gif", "webp", "bmp", "tiff", "tif", "ico", "psd",
			"pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "epub", "mobi",
		}
		local file_ignore_patterns = {}
		for _, ext in ipairs(ignored_extensions) do
			file_ignore_patterns[#file_ignore_patterns + 1] = "%." .. ext .. "$"
			file_ignore_patterns[#file_ignore_patterns + 1] = "%." .. ext:upper() .. "$"
		end
		fz.setup({
			fzf_colors = true,
			winopts = {
				height = 0.85,
				width = 0.85,
				row = 0.35,
				border = "rounded",
				preview = { layout = "flex", flip_columns = 120 },
			},
			files = {
				file_ignore_patterns = file_ignore_patterns,
			},
			-- Register fzf-lua as the vim.ui.select() picker.
			ui_select = {},
		})
		fzf_configured = true
	end
	return fz
end

local function fzf(method, ...)
	return setup_fzf()[method](...)
end

-- Lazily load fzf-lua the first time a builtin picker uses vim.ui.select().
local builtin_ui_select = vim.ui.select
local function lazy_ui_select(items, opts, on_choice)
	setup_fzf()
	-- If fzf-lua deregisters its picker (e.g. after code actions), fall back
	-- to the original picker instead of recursing into this wrapper.
	local picker = vim.ui.select
	if picker == lazy_ui_select then
		return builtin_ui_select(items, opts, on_choice)
	end
	return picker(items, opts, on_choice)
end
vim.ui.select = lazy_ui_select

local function fzf_map(lhs, method, desc)
	map("n", lhs, function()
		fzf(method)
	end, { desc = desc })
end

fzf_map("<leader>ff", "files", "Find files")
fzf_map("<leader>fg", "live_grep", "Live grep")
fzf_map("<leader>fb", "buffers", "Find buffers")
fzf_map("<leader>fh", "help_tags", "Search help")
fzf_map("<leader>fr", "oldfiles", "Recent files")
fzf_map("<leader>fc", "commands", "Search commands")
fzf_map("<leader>fw", "grep_cword", "Search word under cursor")
fzf_map("<leader>fd", "diagnostics_workspace", "Search diagnostics")
fzf_map("<leader>fk", "keymaps", "Search keymaps")
fzf_map("<leader>gs", "git_status", "Git status")
fzf_map("<leader>gc", "git_commits", "Git commits")

------------------------------------------------------------------------
-- Built-in dir.lua directory browser with icons
------------------------------------------------------------------------

-- Directory listings are plain text for navigation; show each entry's icon
-- via inline virtual text after dir.lua renders the listing.
local dir_icons_ns = vim.api.nvim_create_namespace("UserDirIcons")
vim.api.nvim_create_autocmd("User", {
	group = augroup,
	pattern = "DirReadPost",
	desc = "Add icons to dir.lua directory listings",
	callback = function(args)
		local buf = args.buf
		vim.api.nvim_buf_clear_namespace(buf, dir_icons_ns, 0, -1)
		for row, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
			if line ~= "" then
				local is_dir = line:sub(-1) == "/"
				local name = is_dir and line:sub(1, -2) or line
				local icon, hl = MiniIcons.get(is_dir and "directory" or "file", name)
				vim.api.nvim_buf_set_extmark(buf, dir_icons_ns, row - 1, 0, {
					virt_text = { { icon, hl }, { " ", "Normal" } },
					virt_text_pos = "inline",
				})
			end
		end
	end,
})

------------------------------------------------------------------------
-- Completion: blink.cmp (v1)
------------------------------------------------------------------------

require("blink.cmp").setup({
	keymap = {
		preset = "default", -- Ctrl-Space opens completion; Ctrl-N/P or arrows select.
		-- Enter or Tab accepts the selected/first item and otherwise falls back
		-- to newline, snippet placeholder jump, or normal indentation.
		["<CR>"] = { "select_and_accept", "fallback" },
		["<Tab>"] = { "select_and_accept", "snippet_forward", "fallback" },
	},
	appearance = {
		nerd_font_variant = "mono",
	},
	completion = {
		list = {
			selection = {
				preselect = false,
				auto_insert = false,
			},
		},
		documentation = {
			auto_show = true,
			auto_show_delay_ms = 500,
		},
		ghost_text = { enabled = true },
	},
	signature = { enabled = true },
	sources = {
		default = { "lsp", "path", "snippets", "buffer" },
		-- Go: supplement gopls with the full keyword list and local snippets.
		per_filetype = {
			go = { "lsp", "go_keywords", "path", "snippets", "buffer" },
		},
		providers = {
			go_keywords = {
				name = "Go",
				module = "go_keywords",
			},
			lsp = {
				name = "LSP",
				module = "blink.cmp.sources.lsp",
				fallbacks = { "buffer" },
				-- gopls only returns keywords contextually; drop its keyword
				-- items in Go buffers so go_keywords owns them without duplicates.
				transform_items = function(_, items)
					if vim.bo.filetype ~= "go" then
						return items
					end
					local keyword_kind = require("blink.cmp.types").CompletionItemKind.Keyword
					return vim.tbl_filter(function(item)
						return item.kind ~= keyword_kind
					end, items)
				end,
			},
		},
	},
	fuzzy = {
		implementation = "prefer_rust_with_warning",
	},
})

------------------------------------------------------------------------
-- LSP: native Neovim API + nvim-lspconfig + Mason
------------------------------------------------------------------------

-- Blink does not register its capabilities automatically in v1. Apply them to
-- every server config (including ones added later by Mason).
vim.lsp.config("*", {
	capabilities = require("blink.cmp").get_lsp_capabilities(),
})

-- Configure LuaLS before Mason enables it.
vim.lsp.config("lua_ls", {
	settings = {
		Lua = {
			runtime = { version = "LuaJIT" },
			diagnostics = { globals = { "vim" } },
			workspace = {
				checkThirdParty = false,
				library = vim.api.nvim_get_runtime_file("", true),
			},
			telemetry = { enable = false },
		},
	},
})

	-- clangd is retained for C; C++ is intentionally not enabled.
vim.lsp.config("clangd", {
	filetypes = { "c" },
})

-- gopls: staticcheck diagnostics, snippet argument placeholders, and inlay hints.
vim.lsp.config("gopls", {
	settings = {
		gopls = {
			semanticTokens = true,
			usePlaceholders = true,
			staticcheck = true,
			hints = {
				assignVariableTypes = true,
				compositeLiteralFields = true,
				compositeLiteralTypes = true,
				constantValues = true,
				functionTypeParameters = true,
				parameterNames = true,
				rangeVariableTypes = true,
			},
		},
	},
})

-- Use Go's built-in :make compiler setup for builds and the quickfix list.
vim.api.nvim_create_autocmd("FileType", {
	group = augroup,
	pattern = "go",
	desc = "Set Go compiler for :make",
	command = "compiler go",
})

-- EFM is deliberately the only formatter used by format-on-save.
-- The formatter executables are installed by mason-tool-installer below.
local efm_filetypes = {
	"bash",
	"c",
	"css",
	"go",
	"html",
	"javascript",
	"javascriptreact",
	"json",
	"lua",
	"python",
	"sh",
	"typescript",
	"typescriptreact",
	"yaml",
}

local function efm_stdin_formatter(command)
	return { { formatCommand = command, formatStdin = true } }
end

local prettier_cmd = "prettier --stdin-filepath ${INPUT}"
local efm_languages = {
	lua = efm_stdin_formatter("stylua --stdin-filepath ${INPUT} -"),
	python = efm_stdin_formatter("ruff format --stdin-filename ${INPUT} -"),
	javascript = efm_stdin_formatter(prettier_cmd),
	javascriptreact = efm_stdin_formatter(prettier_cmd),
	typescript = efm_stdin_formatter(prettier_cmd),
	typescriptreact = efm_stdin_formatter(prettier_cmd),
	json = efm_stdin_formatter(prettier_cmd),
	html = efm_stdin_formatter(prettier_cmd),
	css = efm_stdin_formatter(prettier_cmd),
	yaml = efm_stdin_formatter(prettier_cmd),
	go = efm_stdin_formatter("goimports"),
	bash = efm_stdin_formatter("shfmt -ln bash -i 2 -"),
	sh = efm_stdin_formatter("shfmt -ln posix -i 2 -"),
	c = efm_stdin_formatter("clang-format --assume-filename=${INPUT}"),
}

vim.lsp.config("efm", {
	filetypes = efm_filetypes,
	init_options = {
		documentFormatting = true,
		documentRangeFormatting = true,
	},
	settings = {
		rootMarkers = { ".git/", "go.mod", "go.work" },
		languages = efm_languages,
	},
})

---Format the buffer with EFM only, synchronously.
---Returns false when no EFM client is attached to the buffer.
---@param bufnr? integer
---@return boolean
local function format_with_efm(bufnr)
	bufnr = bufnr or 0
	local clients = vim.lsp.get_clients({
		bufnr = bufnr,
		name = "efm",
		method = "textDocument/formatting",
	})
	if #clients == 0 then
		return false
	end

	local ok, err = pcall(vim.lsp.buf.format, {
		bufnr = bufnr,
		async = false,
		timeout_ms = 5000,
		filter = function(client)
			return client.name == "efm"
		end,
	})
	if not ok then
		vim.notify("EFM formatting failed: " .. tostring(err), vim.log.levels.WARN)
		return false
	end
	return true
end

-- Format-on-save via EFM only; `<leader>uF` disables it per buffer.
vim.api.nvim_create_autocmd("BufWritePre", {
	group = augroup,
	desc = "Format buffer with EFM before saving",
	callback = function(args)
		if vim.b[args.buf].disable_autoformat then
			return
		end
		format_with_efm(args.buf)
	end,
})

-- Enable LSP configs natively (no need to wait for Mason's registry at startup).
-- The stylua LSP is left off because EFM (stylua) is the single formatter.
local lsp_servers = {
	"bashls",
	"clangd",
	"cssls",
	"dockerls",
	"efm",
	"gopls",
	"html",
	"jsonls",
	"lua_ls",
	"pyright",
	"ts_ls",
	"yamlls",
}
vim.lsp.enable(lsp_servers)
vim.lsp.enable("stylua", false)

-- Put Mason's bin directory on PATH immediately so formatters are available
-- even before Mason's deferred setup runs.
local mason_bin = vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin")
local path = vim.env.PATH or ""
if not path:find(mason_bin, 1, true) then
	vim.env.PATH = mason_bin .. ":" .. path
end

-- Mason loads a large registry and spawns installers; defer that work until
-- after the UI has rendered to keep startup fast.
vim.schedule(function()
	require("mason").setup({
		ui = { border = "rounded" },
	})

	-- Install formatter executables used by EFM.
	require("mason-tool-installer").setup({
		ensure_installed = {
			"goimports",
			"prettier",
			"ruff",
			"shfmt",
			"stylua",
		},
	})

	require("mason-lspconfig").setup({
		ensure_installed = lsp_servers,
		automatic_enable = false,
	})
end)

vim.api.nvim_create_autocmd("LspAttach", {
	group = augroup,
	desc = "LSP keymaps",
	callback = function(args)
		local bufnr = args.buf
		local client = vim.lsp.get_client_by_id(args.data.client_id)
		if not client then
			return
		end

		if client:supports_method("textDocument/inlayHint", bufnr) then
			vim.lsp.inlay_hint.enable(true, { bufnr = bufnr })
		end

		local function lmap(mode, lhs, rhs, desc)
			map(mode, lhs, rhs, { buffer = bufnr, silent = true, desc = desc })
		end

		-- Definition/declaration and workspace symbols have no native 0.13
		-- defaults. Rename, code action, references, implementation, type
		-- definition, document symbol, and diagnostics already use the
		-- built-in gr*/[d/]d/<C-w>d mappings. Keep `gr` as requested.
		lmap("n", "gd", vim.lsp.buf.definition, "Go to definition")
		lmap("n", "gD", vim.lsp.buf.declaration, "Go to declaration")
		lmap("n", "gr", vim.lsp.buf.references, "Find references")
		lmap("n", "<leader>ws", vim.lsp.buf.workspace_symbol, "Workspace symbols")

		if client.name == "efm" and client:supports_method("textDocument/formatting", bufnr) then
			lmap("n", "<leader>cf", function()
				format_with_efm(bufnr)
			end, "Format with EFM")
		end

		-- Reinstall MiniClue's buffer-local triggers after LSP maps are added.
		MiniClue.ensure_buf_triggers(bufnr)
	end,
})

vim.diagnostic.config({
	severity_sort = true,
	update_in_insert = false,
	virtual_text = { spacing = 2, prefix = "●", source = "if_many" },
	float = { border = "rounded", source = "if_many" },
})

-- Diagnostics navigation uses Neovim's built-in [d, ]d, [D, ]D, and <C-w>d.
map("n", "<leader>dl", vim.diagnostic.setloclist, { desc = "Diagnostics to location list" })
map("n", "<leader>uh", function()
	local enabled = vim.lsp.inlay_hint.is_enabled({ bufnr = 0 })
	vim.lsp.inlay_hint.enable(not enabled, { bufnr = 0 })
	vim.notify("Inlay hints " .. (enabled and "disabled" or "enabled"))
end, { desc = "Toggle inlay hints" })

map("n", "<leader>uF", function()
	local bufnr = vim.api.nvim_get_current_buf()
	vim.b[bufnr].disable_autoformat = not vim.b[bufnr].disable_autoformat
	local state = vim.b[bufnr].disable_autoformat and "disabled" or "enabled"
	vim.notify("Autoformat " .. state .. " for this buffer")
end, { desc = "Toggle format-on-save for buffer" })

------------------------------------------------------------------------
-- Lualine
------------------------------------------------------------------------

require("lualine").setup({
	options = {
		theme = "catppuccin-nvim",
		icons_enabled = true,
		component_separators = { left = "", right = "" },
		section_separators = { left = "", right = "" },
		globalstatus = false,
	},
	sections = {
		lualine_a = { "mode" },
		lualine_b = { { "branch", icon = "" }, "diff" },
		lualine_c = {
			{ "filename", path = 1, symbols = { modified = " [+]", readonly = " [RO]" } },
		},
		lualine_x = { "diagnostics", "filetype" },
		lualine_y = { "progress" },
		lualine_z = { "location" },
	},
	inactive_sections = {
		lualine_a = {},
		lualine_b = {},
		lualine_c = { { "filename", path = 0 } },
		lualine_x = { "filetype" },
		lualine_y = {},
		lualine_z = {},
	},
})

vim.api.nvim_create_user_command("FormatEfm", function()
	local formatted = format_with_efm(vim.api.nvim_get_current_buf())
	if not formatted then
		vim.notify("No EFM formatter is attached to this buffer", vim.log.levels.INFO)
	end
end, { desc = "Format current buffer with EFM" })
