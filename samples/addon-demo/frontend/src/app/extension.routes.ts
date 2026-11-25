import { Routes } from '@angular/router';
import { AddonDemoComponent } from './addon-demo.component';

// What the host lazy-loads (manifest frontend.remote.exposedModule = './Extension'). The export must be named Extension.
export const Extension: Routes = [{ path: '', component: AddonDemoComponent }];
