import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import type { Component, TUI } from "@earendil-works/pi-tui";
import { center, truncateToWidth } from "./utils.ts";

const LOGO = [
	"            ",
	"            ",
	"█████████   ",
	"███   ███   ",
	"██████   ███",
	"███      ███",
	"            ",
];

export class OpenTuiHeader implements Component {
	private readonly ctx: ExtensionContext;

	constructor(_pi: ExtensionAPI, ctx: ExtensionContext, _tui: TUI) {
		this.ctx = ctx;
	}

	render(width: number): string[] {
		const paint = (s: string) => this.ctx.ui.theme.fg("accent", s);
		return LOGO.map((line) => truncateToWidth(center(paint(line), width), width, ""));
	}

	invalidate(): void {}
}

export function installHeader(pi: ExtensionAPI, ctx: ExtensionContext): () => void {
	ctx.ui.setHeader((tui) => new OpenTuiHeader(pi, ctx, tui));
	return () => ctx.ui.setHeader(undefined);
}
