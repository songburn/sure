const plain = (text) => (text ?? "").trim().toLowerCase();

// Whether a name under the title of an operation says the same as the title, as
// TransactionsHelper#repeats_title? has it.
export const repeatsTitle = (title, name) => plain(title) === plain(name);
