-- Type definitions for the `maki` global, for luau-lsp / luau-analyze.
-- Starter set covering the APIs this plugin uses, from
-- ~/.local/state/maki/docs/lua-api.md. Extend it as you use more APIs.
--
-- Note: `declare class` is not supported by the current definition-file
-- parser, so handle types are plain recursive `export type` aliases.

export type Buf = {
	line: (self: Buf, text: string) -> (),
	lines: (self: Buf, lines: { string }) -> (),
	set_lines: (self: Buf, lines: { string }, opts: { [string]: any }?) -> (),
	len: (self: Buf) -> number,
	get_lines: (self: Buf) -> { string },
	on: (self: Buf, event: string, callback: (ev: { [string]: any }) -> ()) -> (),
	click: (self: Buf, ev: { [string]: any }) -> (),
}

export type Win = {
	width: number,
	height: number,
	visible: boolean,
	recv: (self: Win, timeout_ms: number?) -> any?,
	set_config: (self: Win, opts: { [string]: any }) -> (),
	set_cursor: (self: Win, row: number) -> (),
	close: (self: Win) -> (),
	is_open: (self: Win) -> boolean,
	show: (self: Win) -> (),
	hide: (self: Win) -> (),
	is_visible: (self: Win) -> boolean,
}

export type Task = {
	cancel: (self: Task) -> (),
}

declare maki: {
	api: {
		register_tool: (spec: { [string]: any }) -> (),
		register_command: (spec: {
			name: string,
			description: string?,
			nargs: (number | string)?,
			handler: (opts: { args: string, fargs: { string } }) -> (),
		}) -> (),
		create_autocmd: (
			event: string | { string },
			opts: { callback: (ev: { event: string, data: { [string]: any } }) -> () }?
		) -> string,
	},

	async: {
		sleep: (ms: number) -> (),
		spawn: (fn: () -> ()) -> Task,
	},

	env: {
		state_dir: () -> string?,
		config_dir: () -> string?,
	},

	fs: {
		read: (path: string, opts: { offset: number?, limit: number? }?) -> (string?, string?),
		joinpath: (...string) -> string,
	},

	json: {
		decode: (str: string, opts: { luanil: { object: boolean?, array: boolean? } }?) -> (any?, string?),
		encode: (value: any) -> string,
	},

	log: {
		debug: (msg: string) -> (),
		info: (msg: string) -> (),
		warn: (msg: string) -> (),
		error: (msg: string) -> (),
	},

	net: {
		request: (
			url: string,
			opts: {
				method: string?,
				headers: { [string]: string }?,
				body: (string | buffer)?,
				timeout: number?,
				max_bytes: number?,
				retry: number?,
				line_match: string?,
			}?
		) -> (
			{
				body: string,
				status: number,
				content_type: string,
				headers: { [string]: string },
			}?,
			string?
		),
	},

	provider: {
		register: (spec: {
			slug: string,
			display_name: string,
			codec: string?,
			base: string?,
			base_url: string?,
			api_key_env: string?,
			default_model: string?,
			login_url: string?,
			family: string?,
			accepts_arbitrary_models: boolean?,
			[string]: any,
		}) -> (),
	},

	session: {
		current: () -> (string?, string?),
	},

	ui: {
		buf: (opts: { scratch: boolean? }?) -> Buf,
		flash: (msg: string) -> (),
		open_win: (buf: Buf, opts: { [string]: any }) -> Win,
		status_segment: (opts: {
			id: string?,
			text: string?,
			style: string?,
			session: string?,
			remove: boolean?,
		}?) -> (),
	},

	uv: {
		os_getenv: (name: string) -> string?,
		gettimeofday: () -> (number, number),
	},
}
