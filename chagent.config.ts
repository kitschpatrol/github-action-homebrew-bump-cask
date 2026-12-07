import { defineConfig } from '@kitschpatrol/chagent'

export default defineConfig({
	tagPatterns: ['v{version}', 'upstream/v{version}'],
})
