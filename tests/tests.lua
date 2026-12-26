local helpers = require("tests.test_helpers")
local plugin = require("send-to-repl")

describe("send-to-repl tests", function()
	after_each(function()
		helpers.cleanup_terminals()
	end)

	it("send_line executes python expressions", function()
		local buf = helpers.create_test_buffer({ "print(10 + 20)" })
		plugin.send_line()
		local success = helpers.expect_repl_output("30", 10000)
		assert.is_true(success, "Failed to find '30' in REPL output for send_line")
	end)

	it("send_word sends word under cursor without modifying registers", function()
		vim.fn.setreg("v", "KEEP_ME")
		local buf = helpers.create_test_buffer({ "print(42)" })
		vim.api.nvim_win_set_cursor(0, { 1, 6 }) -- cursor on 42
		plugin.send_word()
		local success = helpers.expect_repl_output("42", 10000)
		assert.is_true(success, "Failed to find '42' in REPL output for send_word")
		assert.are.same("KEEP_ME", vim.fn.getreg("v"), "Register 'v' should not be modified")
	end)

	it("send_paragraph sends paragraph without modifying registers", function()
		vim.fn.setreg("v", "KEEP_ME")
		local content = {
			"def multiply(a, b):",
			"    return a * b",
			"",
			"print(multiply(3, 4))",
		}
		local buf = helpers.create_test_buffer(content)
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		plugin.send_paragraph()

		vim.api.nvim_win_set_cursor(0, { 4, 0 })
		plugin.send_line()

		local success = helpers.expect_repl_output("12", 10000)
		assert.is_true(success, "Failed to find '12' in REPL output for send_paragraph")
		assert.are.same("KEEP_ME", vim.fn.getreg("v"), "Register 'v' should not be modified")
	end)

	it("send_cell executes code within '# %%' cell boundaries", function()
		local content = {
			"# %% Setup cell",
			"x = 100",
			"# %% Calculation cell",
			"y = x * 2",
			"print(f'Cell result: {y}')",
			"# %% Next cell",
			"z = 999",
		}
		local buf = helpers.create_test_buffer(content)
		-- Execute first cell
		vim.api.nvim_win_set_cursor(0, { 2, 0 })
		plugin.send_cell()

		-- Execute second cell
		vim.api.nvim_win_set_cursor(0, { 4, 0 })
		plugin.send_cell()

		local success = helpers.expect_repl_output("Cell result: 200", 5000)
		assert.is_true(success, "Failed to find cell result in REPL output")
	end)

	it("send_file executes entire buffer", function()
		local content = {
			"a = 5",
			"b = 7",
			"print(f'Sum: {a + b}')",
		}
		local buf = helpers.create_test_buffer(content)
		plugin.send_file()

		local success = helpers.expect_repl_output("Sum: 12", 5000)
		assert.is_true(success, "Failed to find 'Sum: 12' in REPL output for send_file")
	end)

	it("send_range sends specific line numbers", function()
		local content = {
			"ignore_me = 1",
			"active_val = 88",
			"print(f'Active: {active_val}')",
			"ignore_too = 9",
		}
		local buf = helpers.create_test_buffer(content)
		plugin.send_range(2, 3)

		local success = helpers.expect_repl_output("Active: 88", 5000)
		assert.is_true(success, "Failed to find 'Active: 88' in REPL output for send_range")
	end)

	it("send_raw and send send custom text directly", function()
		helpers.create_test_buffer({ "" })
		plugin.send("print('Hello from send()')")
		local success = helpers.expect_repl_output("Hello from send()", 5000)
		assert.is_true(success, "Failed to find custom text in REPL output")
	end)

	it("registers user commands", function()
		local commands = vim.api.nvim_get_commands({})
		assert.is_not_nil(commands["SendToReplLine"])
		assert.is_not_nil(commands["SendToReplWord"])
		assert.is_not_nil(commands["SendToReplParagraph"])
		assert.is_not_nil(commands["SendToReplVisual"])
		assert.is_not_nil(commands["SendToReplCell"])
		assert.is_not_nil(commands["SendToReplFile"])
		assert.is_not_nil(commands["SendToReplToggle"])
		assert.is_not_nil(commands["SendToReplRestart"])
		assert.is_not_nil(commands["SendToReplClear"])
		assert.is_not_nil(commands["SendToReplInterrupt"])
		assert.is_not_nil(commands["SendToReplSend"])
		assert.is_not_nil(commands["SendToReplWith"])
		assert.is_not_nil(commands["SendToReplStart"])
		assert.is_not_nil(commands["SendToReplCmd"])
		assert.is_not_nil(commands["SendToReplCommand"])
	end)

	it("has_venv correctly detects environment presence and absence", function()
		local temp_dir = vim.fn.tempname()
		vim.fn.mkdir(temp_dir, "p")

		-- In clean temp dir without venv or project
		local detected, _ = plugin.has_venv(temp_dir)
		assert.is_false(detected, "Should not detect venv in empty directory")

		-- With .venv folder
		local venv_path = temp_dir .. "/.venv"
		vim.fn.mkdir(venv_path, "p")
		detected, _ = plugin.has_venv(temp_dir)
		assert.is_true(detected, "Should detect .venv folder")

		-- Cleanup
		vim.fn.delete(temp_dir, "rf")

		-- With VIRTUAL_ENV env variable
		local orig_venv = vim.env.VIRTUAL_ENV
		local dummy_venv = vim.fn.tempname()
		vim.fn.mkdir(dummy_venv, "p")
		vim.env.VIRTUAL_ENV = dummy_venv

		assert.is_true(plugin.has_venv(), "Should detect active VIRTUAL_ENV")

		-- Restore env
		vim.fn.delete(dummy_venv, "rf")
		vim.env.VIRTUAL_ENV = orig_venv
	end)

	it("get_repl_command includes no_venv_packages when no venv is present", function()
		plugin.setup({
			repls = {
				python = {
					no_venv_packages = { "pandas" },
				},
			},
		})

		local temp_empty = vim.fn.tempname()
		vim.fn.mkdir(temp_empty, "p")

		-- Save and temporarily clear VIRTUAL_ENV if any
		local orig_venv = vim.env.VIRTUAL_ENV
		vim.env.VIRTUAL_ENV = nil

		local cmd = plugin.get_repl_command({ ft = "python", silent = true })
		assert.is_not_nil(cmd:match("%-%-with%s+ipython"), "Command should contain --with ipython")
		assert.is_not_nil(cmd:match("%-%-with%s+pandas"), "Command should contain --with pandas")

		-- Reset
		vim.env.VIRTUAL_ENV = orig_venv
		vim.fn.delete(temp_empty, "rf")
		plugin.setup({
			repls = {
				python = {
					no_venv_packages = {},
				},
			},
		})
	end)

	it("get_repl_command supports on-demand packages", function()
		local cmd = plugin.get_repl_command({ ft = "python", packages = "pandas, polars", silent = true })
		assert.is_not_nil(cmd:match("%-%-with%s+pandas"), "Command should contain --with pandas")
		assert.is_not_nil(cmd:match("%-%-with%s+polars"), "Command should contain --with polars")
		assert.is_not_nil(cmd:match("%-%-with%s+ipython"), "Command should contain --with ipython")
	end)

	it("get_repl_command supports custom cmd override", function()
		local custom = "uv run --with pandas,ipython -- ipython"
		local cmd = plugin.get_repl_command({ cmd = custom })
		assert.are.same(custom, cmd)

		-- Also test that cmd override works for unconfigured filetypes
		local custom_unconfigured = plugin.get_repl_command({ ft = "unknown_ft_xyz", cmd = ".venv/bin/ipython" })
		assert.are.same(".venv/bin/ipython", custom_unconfigured)
	end)

	it("start_repl launches and executes in REPL with custom packages", function()
		helpers.create_test_buffer({ "print('custom_repl_ok')" })
		plugin.start_repl({ packages = "requests", silent = true })
		plugin.send_line()
		local success = helpers.expect_repl_output("custom_repl_ok", 10000)
		assert.is_true(success, "Failed to find 'custom_repl_ok' in REPL output")
	end)

	it("start_repl_cmd launches and executes in REPL with custom startup command", function()
		helpers.create_test_buffer({ "print('custom_cmd_ok')" })
		plugin.start_repl_cmd("python3 -i", { silent = true })
		plugin.send_line()
		local success = helpers.expect_repl_output("custom_cmd_ok", 10000)
		assert.is_true(success, "Failed to find 'custom_cmd_ok' in REPL output")
	end)
end)

-- Adding these for tab idea

describe("tab-scoped REPLs", function()
	local repl = require("send-to-repl")

	local function cleanup_all_repls()
		-- Close extra tabs first
		vim.cmd("silent! tabonly!")
		-- Stop and delete any remaining REPL buffers
		for _, buf in ipairs(vim.api.nvim_list_bufs()) do
			if vim.api.nvim_buf_is_valid(buf) and vim.b[buf].send_to_repl then
				local job_id = vim.b[buf].terminal_job_id
				if job_id then
					pcall(vim.fn.jobstop, job_id)
				end
				pcall(vim.api.nvim_buf_delete, buf, { force = true })
			end
		end
	end

	before_each(function()
		cleanup_all_repls()
		repl.setup({
			scope = "tab",
			wait_for_prompt = false,
			layout = { split = "vertical" },
		})
	end)

	after_each(function()
		cleanup_all_repls()
		repl.setup({ scope = "global" })
	end)

	it("spawns independent REPL buffers and jobs per tab", function()
		local job1, buf1 = repl.start_repl({ cmd = "sh", silent = true })
		assert.is_truthy(job1)
		assert.is_true(vim.api.nvim_buf_is_valid(buf1))

		vim.cmd("tabnew")
		local job2, buf2 = repl.start_repl({ cmd = "sh", silent = true })
		assert.is_truthy(job2)
		assert.is_true(vim.api.nvim_buf_is_valid(buf2))

		assert.are_not.equal(buf1, buf2)
		assert.are_not.equal(job1, job2)
		assert.are_not.equal(vim.b[buf1].send_to_repl_tab, vim.b[buf2].send_to_repl_tab)
	end)

	it("keeps last_custom_opts isolated per tab on restart_repl", function()
		local tab1 = vim.api.nvim_get_current_tabpage()
		local _, buf1 = repl.start_repl({ cmd = "sh -s tab1", silent = true })
		assert.are.equal("sh -s tab1", vim.b[buf1].send_to_repl_cmd)

		vim.cmd("tabnew")
		local _, buf2 = repl.start_repl({ cmd = "sh -s tab2", silent = true })
		assert.are.equal("sh -s tab2", vim.b[buf2].send_to_repl_cmd)

		-- Switch back to Tab 1 and restart: should keep Tab 1's command
		vim.api.nvim_set_current_tabpage(tab1)
		local _, restarted_buf1 = repl.restart_repl()
		assert.are.equal("sh -s tab1", vim.b[restarted_buf1].send_to_repl_cmd)
	end)

	it("reopens the current tab's hidden REPL on toggle_repl instead of jumping to Tab 1", function()
		repl.start_repl({ cmd = "sh", silent = true })

		vim.cmd("tabnew")
		local tab2 = vim.api.nvim_get_current_tabpage()
		local _, buf2 = repl.start_repl({ cmd = "sh", silent = true })

		-- Close Tab 2's REPL window while keeping its buffer alive
		local win2 = vim.fn.win_findbuf(buf2)[1]
		assert.is_truthy(win2)
		vim.api.nvim_win_close(win2, true)
		assert.is_true(vim.api.nvim_buf_is_valid(buf2))

		-- Toggling in Tab 2 should reopen buf2 inside Tab 2
		repl.toggle_repl()
		assert.are.equal(tab2, vim.api.nvim_get_current_tabpage())
		assert.are.equal(buf2, vim.api.nvim_get_current_buf())
	end)

	it("cleans up the closed tab's REPL on TabClosed without affecting Tab 1", function()
		local job1, buf1 = repl.start_repl({ cmd = "sh", silent = true })

		vim.cmd("tabnew")
		local job2, buf2 = repl.start_repl({ cmd = "sh", silent = true })

		vim.cmd("tabclose")

		-- Tab 2's REPL buffer and job should be cleaned up
		local cleaned = vim.wait(1000, function()
			local buf_gone = not vim.api.nvim_buf_is_valid(buf2)
			local job_gone = next(vim.api.nvim_get_chan_info(job2)) == nil
			return buf_gone and job_gone
		end)
		assert.is_true(cleaned)

		-- Tab 1's REPL should still be alive
		assert.is_true(vim.api.nvim_buf_is_valid(buf1))
		assert.is_not_nil(next(vim.api.nvim_get_chan_info(job1)))
	end)

	it("reuses Tab 1's REPL across tabs when scope is global", function()
		repl.setup({ scope = "global", wait_for_prompt = false })

		local _, buf1 = repl.start_repl({ cmd = "sh", silent = true })
		vim.cmd("tabnew")

		-- toggle_repl in Tab 2 should jump to Tab 1's existing REPL buffer
		repl.toggle_repl()
		assert.are.equal(buf1, vim.api.nvim_get_current_buf())
	end)
end)
