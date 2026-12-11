<script lang="ts">
  // Färgen vid en klass i en klasstabell: en färgväljare för en färgad klass (en ny färg gör färgskalan till
  // en egen, se medKlassfarg i lager.ts), och en tom ruta för en klass utan färg.
  type Props = {
    varde: number;
    farg: string | undefined;
    /** Färgväljarens namn för skärmläsare, standard "Färg för värdet <värde>". */
    etikett?: string;
    onvalj: (farg: string) => void;
  };
  let { varde, farg, etikett, onvalj }: Props = $props();
</script>

{#if farg}
  <input type="color" class="farg" value={farg} aria-label={etikett ?? `Färg för värdet ${varde}`} onchange={(e) => onvalj(e.currentTarget.value)} />
{:else}
  <span class="farg ingen" role="img" aria-label="ingen färg"></span>
{/if}

<style>
  .farg {
    display: inline-block;
    box-sizing: border-box;
    width: 26px;
    height: 22px;
    vertical-align: middle;
    border-radius: 3px;
  }
  input.farg {
    padding: 1px;
    border: 1px solid var(--kant);
    background: var(--yta);
    cursor: pointer;
  }
  .ingen {
    border: 1px dashed var(--kant);
  }
</style>
