import { Component } from '@angular/core';

// A fixture page: it exists so the agent loads and shows who it is. Dependencies are declared in the console, not here.
@Component({
  selector: 'sm-dep-base',
  template: `
    <div class="card"><div class="card-body">
      <h4>Dependency Base</h4>
      <p>This is the sample agent <code>duplo.samples.dep-base</code>. It has no features of its own.</p>
    </div></div>
  `,
})
export class DepBaseComponent {}
