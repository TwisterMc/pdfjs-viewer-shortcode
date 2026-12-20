const assert = require( 'node:assert/strict' );
const fs = require( 'node:fs' );
const path = require( 'node:path' );
const test = require( 'node:test' );
const vm = require( 'node:vm' );
const { renderToStaticMarkup } = require( 'react-dom/server' );
const jsxRuntime = require( 'react/jsx-runtime' );

const bundle = fs.readFileSync(
	path.join( __dirname, '../blocks/build/index.js' ),
	'utf8'
);

function loadBlock( useBlockProps ) {
	let registeredBlock;
	const blockEditor = {
		InspectorControls: 'inspector-controls',
		MediaUpload: 'media-upload',
	};
	if ( useBlockProps ) {
		blockEditor.useBlockProps = useBlockProps;
	}

	vm.runInNewContext( bundle, {
		window: { ReactJSXRuntime: jsxRuntime },
		wp: {
			i18n: { __: ( text ) => text },
			blocks: {
				registerBlockType( name, settings ) {
					assert.equal( name, 'pdfjsblock/pdfjs-embed' );
					registeredBlock = settings;
				},
			},
			blockEditor,
			components: {},
		},
		URLSearchParams,
	} );
	return registeredBlock;
}

const attributes = {
	imageURL: 'https://example.com/file.pdf',
	imgID: 42,
	imgTitle: 'Example',
	viewerWidth: 0,
	viewerHeight: 800,
	viewerScale: 'auto',
	showDownload: true,
	showPrint: true,
	showFullscreen: true,
	openFullscreen: false,
	fullscreenText: 'View Fullscreen',
};

test( 'API v3 applies editor wrapper props and preserves saved markup', () => {
	function useBlockProps( props ) {
		return { ...props, 'data-block': 'editor-wrapper' };
	}
	useBlockProps.save = ( props ) => ( {
		...props,
		className: `wp-block-pdfjsblock-pdfjs-embed ${ props.className } custom-class`,
	} );

	const block = loadBlock( useBlockProps );
	const edit = block.edit( { attributes, setAttributes() {} } );

	assert.equal( block.apiVersion, 3 );
	assert.equal( edit[ 1 ].props.className, 'pdfjs-wrapper' );
	assert.equal( edit[ 1 ].props[ 'data-block' ], 'editor-wrapper' );
	assert.equal(
		renderToStaticMarkup( block.save( { attributes } ) ),
		'<div class="wp-block-pdfjsblock-pdfjs-embed pdfjs-wrapper custom-class">[pdfjs-viewer attachment_id=42 url=https://example.com/file.pdf viewer_width=0 viewer_height=800 download=true print=true fullscreen=true fullscreen_target=false fullscreen_text=&quot;View Fullscreen&quot;]</div>'
	);
} );

test( 'older WordPress without useBlockProps retains the original markup', () => {
	const block = loadBlock();
	const edit = block.edit( { attributes, setAttributes() {} } );

	assert.equal( edit[ 1 ].props.className, 'pdfjs-wrapper' );
	assert.equal(
		renderToStaticMarkup( block.save( { attributes } ) ),
		'<div class="pdfjs-wrapper">[pdfjs-viewer attachment_id=42 url=https://example.com/file.pdf viewer_width=0 viewer_height=800 download=true print=true fullscreen=true fullscreen_target=false fullscreen_text=&quot;View Fullscreen&quot;]</div>'
	);
} );
