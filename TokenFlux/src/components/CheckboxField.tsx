import { useId } from 'react';

/** Accessible labelled checkbox used across the TokenFlux pages. */
export function CheckboxField({
  label,
  checked,
  onChange,
  hint,
  disabled,
}: {
  label: string;
  checked: boolean;
  onChange: (checked: boolean) => void;
  hint?: string;
  disabled?: boolean;
}) {
  const id = useId();
  return (
    <div className="flex items-start gap-2">
      <input
        id={id}
        type="checkbox"
        className="mt-0.5 h-3.5 w-3.5 shrink-0 cursor-pointer rounded border-borderstrong accent-[var(--accent)] disabled:cursor-not-allowed"
        checked={checked}
        disabled={disabled}
        onChange={(e) => onChange(e.target.checked)}
      />
      <label htmlFor={id} className={`text-[12px] leading-snug ${disabled ? 'text-faint' : 'cursor-pointer text-muted'}`}>
        {label}
        {hint ? <span className="mt-0.5 block text-[11px] text-faint">{hint}</span> : null}
      </label>
    </div>
  );
}
