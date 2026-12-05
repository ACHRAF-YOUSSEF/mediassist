# Append to your Kaggle notebook AFTER the original code (model, tokenizer, reply() already defined).
# Upload lang_layer.py next to the notebook first (or paste it into a cell).
# Trick: `model.disable_adapter()` turns the LoRA off, so the *base* Gemma does the translation
# and the fine-tuned weights only do the diagnosis. No second model needed for testing.
from lang_layer import (detect_language, to_english_prompt, from_english_prompt, terms_prompt,
                        parse_terms_json, parse_diagnoses, render_final)


def _translate(prompt, max_new_tokens=300):
    with model.disable_adapter():
        return reply([{"role": "user", "content": prompt}], max_new_tokens=max_new_tokens)


def consult_multilingual(first_message, hint="auto", max_turns=40):
    lang = detect_language(first_message, hint)
    print(f"[lang] detected: {lang}")
    to_en = (lambda t: t) if lang.code == "en" else (lambda t: _translate(to_english_prompt(t, lang)))

    english = to_en(first_message)
    print(f"[EN] {english}")
    messages = [{"role": "user", "content": english}]

    for _ in range(max_turns):
        answer = reply(messages)                                   # diagnosis model (LoRA on)
        diagnoses = parse_diagnoses(answer)
        if diagnoses:
            names_en = [d["name"] for d in diagnoses]
            names = names_en if lang.code == "en" else parse_terms_json(_translate(terms_prompt(names_en, lang)), names_en)
            print("\nAI:\n" + render_final(diagnoses, names, lang))
            return diagnoses
        shown = answer if lang.code == "en" else _translate(from_english_prompt(answer, lang))
        print(f"\nAI: {shown}\n    [EN: {answer}]")
        user_text = input("You: ")
        messages.append({"role": "assistant", "content": answer})
        messages.append({"role": "user", "content": to_en(user_text)})
    print("(stopped: too many questions)")


start = input("Describe the patient / وصف المريض / décrivez le patient: ")
consult_multilingual(start)
