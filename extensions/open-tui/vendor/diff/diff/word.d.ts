// Type declaration for the vendored word diff. The runtime implementation is
// word.js in this directory, vendored byte-for-byte from jsdiff (the "diff"
// package) v9.0.0, BSD-3-Clause (see ../LICENSE). It imports ./base.js and
// ../util/string.js; both are self-contained. Only diffWordsWithSpace is used.

export interface DiffChange {
	value: string;
	added: boolean;
	removed: boolean;
}

export interface WordDiffOptions {
	maxEditLength?: number;
	timeout?: number;
}

/**
 * Word-level diff keeping whitespace as part of the tokens. Returns null when
 * the diff aborts (edit length exceeds maxEditLength, or the timeout elapses).
 */
export declare function diffWordsWithSpace(oldStr: string, newStr: string, options?: WordDiffOptions): DiffChange[] | null;
