Ext.define('SYNO.SDS.VNT2.Instance', {
        extend: 'SYNO.SDS.AppInstance',
        appWindowName: 'SYNO.SDS.VNT2.Main',
        constructor: function() {
                this.callParent(arguments);
        }
});

Ext.define('SYNO.SDS.VNT2.Main', {
        extend: 'SYNO.SDS.AppWindow',
        appInstance: null,

        constructor: function(cfg) {
                this.appInstance = cfg.appInstance;

                var config = Ext.apply({
                        resizable: true,
                        maximizable: true,
                        minimizable: true,
                        width: 1200,
                        height: 800,
                        minWidth: 760,
                        minHeight: 520,
                        layout: 'fit',
                        items: [
                                new Ext.BoxComponent({
                                        height: '100%',
                                        html: '<iframe title="VNT2" src="/webman/3rdparty/vnt2/index.html?v=24" frameborder="0" width="100%" height="100%" style="display:block"></iframe>'
                                })
                        ]
                }, cfg);

                this.callParent([config]);
        }
});
