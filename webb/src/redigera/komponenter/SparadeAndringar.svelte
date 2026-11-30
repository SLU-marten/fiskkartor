<script lang="ts">
  // Resultatet av "Börja om från deras version" (jobbet borja_om): mappen med kopiorna av de egna
  // ändringarna och filerna i den, eller att inget behövde sparas. Med en Excelfil står också vad man gör
  // med den: nya kartor läses in igen i Ny omgång, ändringar i befintliga kartor görs om för hand (verktyget
  // läser inte in dem). Visas i Skicka-dialogen och i sidans jobbrad när dialogen stängdes under jobbet.
  import type { BorjaOmResultat } from '../api';

  type Props = { resultat: BorjaOmResultat };
  let { resultat }: Props = $props();

  const namn = (sokvag: string) => sokvag.split(/[/\\]/).pop() ?? sokvag;
</script>

<div class="notis" role="status">
  {#if resultat.mapp && resultat.kopior.length > 0}
    <p>Dina egna ändringar är sparade i mappen <code>{resultat.mapp}</code>:</p>
    <ul>
      {#each resultat.kopior as k (k)}
        <li><code>{namn(k)}</code></li>
      {/each}
    </ul>
    {#if resultat.fil}
      <p>
        Nya kartor läser du in igen med <strong>Fyll i från Excel</strong> i Ny omgång. Ändringar i befintliga kartor gör du om i kartan, eller med
        <strong>Ändra fält</strong>, med Excelfilen som underlag.
      </p>
    {/if}
  {:else}
    <p>Inga egna ändringar behövde sparas.</p>
  {/if}
</div>

<style>
  p {
    margin: 0;
  }
  ul {
    margin: 0.25rem 0 0.5rem;
    padding-left: 1.25rem;
  }
  strong {
    font-weight: 500;
  }
  code {
    overflow-wrap: anywhere;
  }
</style>
