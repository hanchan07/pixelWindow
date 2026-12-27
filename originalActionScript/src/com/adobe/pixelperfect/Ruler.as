package com.adobe.pixelperfect
{
   import flash.desktop.Clipboard;
   import flash.desktop.ClipboardFormats;
   import flash.desktop.NativeApplication;
   import flash.display.NativeMenu;
   import flash.display.NativeMenuItem;
   import flash.display.NativeWindow;
   import flash.display.NativeWindowInitOptions;
   import flash.display.NativeWindowResize;
   import flash.display.NativeWindowSystemChrome;
   import flash.display.NativeWindowType;
   import flash.display.Sprite;
   import flash.display.StageAlign;
   import flash.display.StageDisplayState;
   import flash.display.StageScaleMode;
   import flash.events.Event;
   import flash.events.FullScreenEvent;
   import flash.events.KeyboardEvent;
   import flash.events.MouseEvent;
   import flash.events.NativeWindowBoundsEvent;
   import flash.geom.Point;
   import flash.geom.Rectangle;
   import flash.text.TextField;
   import flash.text.TextFormat;
   import flash.ui.Keyboard;
   
   public class Ruler extends NativeWindow
   {
      
      private static var GRIPPER_SIZE:uint = 20;
      
      private var copyWidthMenuItem:NativeMenuItem;
      
      private var fullScreenMenuItem:NativeMenuItem;
      
      private var tooltip:Tooltip;
      
      private var presetsMenuItem:NativeMenuItem;
      
      private var copyMenuItem:NativeMenuItem;
      
      private var onTopMenuItem:NativeMenuItem;
      
      private var preset1280x800MenuItem:NativeMenuItem;
      
      private var copyHeightMenuItem:NativeMenuItem;
      
      private var closeMenuItem:NativeMenuItem;
      
      private var hrMenuItem:NativeMenuItem;
      
      private var sprite:Sprite;
      
      private var dimensions:TextField;
      
      private var xTicks:Array;
      
      private var exitMenuItem:NativeMenuItem;
      
      private var newRulerMenuItem:NativeMenuItem;
      
      private var preset800x600MenuItem:NativeMenuItem;
      
      private var cm:NativeMenu;
      
      private var helpMenuItem:NativeMenuItem;
      
      private var preset1024x768MenuItem:NativeMenuItem;
      
      private var yTicks:Array;
      
      public function Ruler(param1:uint = 300, param2:uint = 300, param3:int = 50, param4:int = 50, param5:Number = 0.4)
      {
         var _loc7_:TextFormat = null;
         var _loc8_:TextField = null;
         var _loc9_:TextField = null;
         var _loc11_:TextFormat = null;
         var _loc6_:NativeWindowInitOptions = new NativeWindowInitOptions();
         _loc6_.type = NativeWindowType.UTILITY;
         _loc6_.systemChrome = NativeWindowSystemChrome.NONE;
         _loc6_.transparent = true;
         super(_loc6_);
         this.title = "PixelWindow";
         this.activate();
         this.alwaysInFront = false;
         this.x = param3;
         this.y = param4;
         this.width = param1;
         this.height = param2;
         minSize = new Point(15,15);
         this.sprite = new Sprite();
         this.sprite.alpha = param5;
         this.sprite.useHandCursor = true;
         this.sprite.buttonMode = true;
         this.cm = new NativeMenu();
         this.newRulerMenuItem = new NativeMenuItem("New");
         this.fullScreenMenuItem = new NativeMenuItem("Full Screen");
         this.presetsMenuItem = new NativeMenuItem("Presets");
         this.preset800x600MenuItem = new NativeMenuItem("800x600");
         this.preset1024x768MenuItem = new NativeMenuItem("1024x768");
         this.preset1280x800MenuItem = new NativeMenuItem("1280x800");
         this.onTopMenuItem = new NativeMenuItem("Keep On Top");
         this.copyMenuItem = new NativeMenuItem("Copy");
         this.copyWidthMenuItem = new NativeMenuItem("Width");
         this.copyHeightMenuItem = new NativeMenuItem("Height");
         this.exitMenuItem = new NativeMenuItem("Exit");
         this.closeMenuItem = new NativeMenuItem("Close Window");
         this.hrMenuItem = new NativeMenuItem(null,true);
         this.helpMenuItem = new NativeMenuItem("Help");
         this.newRulerMenuItem.addEventListener(Event.SELECT,this.onNewRulerMenuItem);
         this.fullScreenMenuItem.addEventListener(Event.SELECT,this.onFullScreenMenuItem);
         this.preset800x600MenuItem.addEventListener(Event.SELECT,this.resizeTo);
         this.preset1024x768MenuItem.addEventListener(Event.SELECT,this.resizeTo);
         this.preset1280x800MenuItem.addEventListener(Event.SELECT,this.resizeTo);
         this.copyWidthMenuItem.addEventListener(Event.SELECT,this.onCopy);
         this.copyHeightMenuItem.addEventListener(Event.SELECT,this.onCopy);
         this.onTopMenuItem.addEventListener(Event.SELECT,this.toggleAlwaysInFront);
         this.closeMenuItem.addEventListener(Event.SELECT,this.onCloseMenuItem);
         this.exitMenuItem.addEventListener(Event.SELECT,this.onExitMenuItem);
         this.helpMenuItem.addEventListener(Event.SELECT,this.onHelpMenuItem);
         this.cm.addItem(this.newRulerMenuItem);
         this.cm.addItem(this.fullScreenMenuItem);
         this.presetsMenuItem.submenu = new NativeMenu();
         this.presetsMenuItem.submenu.addItem(this.preset800x600MenuItem);
         this.presetsMenuItem.submenu.addItem(this.preset1024x768MenuItem);
         this.presetsMenuItem.submenu.addItem(this.preset1280x800MenuItem);
         this.cm.addItem(this.presetsMenuItem);
         this.cm.addItem(this.onTopMenuItem);
         this.copyMenuItem.submenu = new NativeMenu();
         this.copyMenuItem.submenu.addItem(this.copyWidthMenuItem);
         this.copyMenuItem.submenu.addItem(this.copyHeightMenuItem);
         this.cm.addItem(this.copyMenuItem);
         this.cm.addItem(this.closeMenuItem);
         this.cm.addItem(this.exitMenuItem);
         this.cm.addItem(this.hrMenuItem);
         this.cm.addItem(this.helpMenuItem);
         stage.align = StageAlign.TOP_LEFT;
         stage.scaleMode = StageScaleMode.NO_SCALE;
         stage.addChild(this.sprite);
         _loc7_ = new TextFormat();
         _loc7_.font = "Verdana";
         _loc7_.color = 0;
         _loc7_.size = 10;
         this.xTicks = new Array();
         this.yTicks = new Array();
         var _loc10_:uint = 0;
         while(_loc10_ < 40)
         {
            _loc8_ = new TextField();
            _loc8_.defaultTextFormat = _loc7_;
            _loc8_.selectable = false;
            _loc8_.mouseEnabled = false;
            _loc8_.height = 15;
            _loc8_.text = String(_loc10_ * 50);
            this.xTicks.push(_loc8_);
            _loc9_ = new TextField();
            _loc9_.defaultTextFormat = _loc7_;
            _loc9_.selectable = false;
            _loc9_.mouseEnabled = false;
            _loc9_.height = 15;
            _loc9_.width = 10;
            _loc9_.text = String(_loc10_ * 50);
            this.yTicks.push(_loc9_);
            _loc10_++;
         }
         this.addEventListener(Event.RESIZE,this.onWindowResize);
         this.addEventListener(Event.CLOSING,this.onClosing);
         this.sprite.addEventListener(MouseEvent.MOUSE_DOWN,this.onMouseDown);
         this.sprite.addEventListener(MouseEvent.RIGHT_CLICK,this.onRightClick);
         this.sprite.addEventListener(MouseEvent.MOUSE_WHEEL,this.onMouseWheel);
         this.sprite.doubleClickEnabled = true;
         this.sprite.addEventListener(MouseEvent.DOUBLE_CLICK,this.onDoubleClick);
         stage.addEventListener(KeyboardEvent.KEY_DOWN,this.onKeyDown);
         stage.addEventListener(FullScreenEvent.FULL_SCREEN,this.onFullScreen);
         _loc11_ = new TextFormat();
         _loc11_.font = "Verdana";
         _loc11_.color = 0;
         _loc11_.size = 12;
         _loc11_.bold = true;
         _loc11_.align = "center";
         this.dimensions = new TextField();
         this.dimensions.width = 100;
         this.dimensions.height = 20;
         this.dimensions.border = false;
         this.dimensions.selectable = false;
         this.dimensions.mouseEnabled = false;
         this.dimensions.defaultTextFormat = _loc11_;
         this.stage.addChild(this.dimensions);
         this.updateDimensions(param1,param2);
         this.drawTicks(param1,param2);
         visible = true;
      }
      
      private function toggleAlwaysInFront(param1:Event) : void
      {
         this.alwaysInFront = !this.alwaysInFront;
         this.onTopMenuItem.checked = this.alwaysInFront;
      }
      
      private function onCloseMenuItem(param1:Event) : void
      {
         this.onClosing(param1);
         close();
      }
      
      private function drawTicks(param1:int, param2:int) : void
      {
         var _loc4_:TextField = null;
         var _loc5_:uint = 0;
         this.sprite.graphics.clear();
         this.sprite.graphics.beginFill(8755187);
         this.sprite.graphics.drawRect(0,0,param1,param2);
         this.sprite.graphics.endFill();
         var _loc3_:uint = 0;
         _loc5_ = 10;
         while(_loc5_ < param1)
         {
            if(_loc5_ % 50 == 0)
            {
               _loc3_ = 15;
               _loc4_ = TextField(this.xTicks[_loc5_ / 50]);
               if(this.sprite.contains(_loc4_))
               {
                  this.stage.removeChild(_loc4_);
               }
               this.stage.addChild(_loc4_);
               _loc4_.width = 100;
               _loc4_.x = _loc5_ < 100 ? _loc5_ - 9 : _loc5_ - 12;
               _loc4_.y = 15;
            }
            else
            {
               _loc3_ = 10;
            }
            this.sprite.graphics.beginFill(0);
            this.sprite.graphics.drawRect(_loc5_,0,1,_loc3_);
            this.sprite.graphics.beginFill(16777215);
            this.sprite.graphics.drawRect(_loc5_ + 1,1,1,_loc3_);
            if(_loc5_ < param1 - 5)
            {
               this.sprite.graphics.beginFill(0);
               this.sprite.graphics.drawRect(_loc5_,param2 - _loc3_,1,_loc3_);
            }
            _loc5_ += 5;
         }
         _loc3_ = 0;
         _loc5_ = 10;
         while(_loc5_ < param2)
         {
            if(_loc5_ % 50 == 0)
            {
               _loc3_ = 15;
               _loc4_ = TextField(this.yTicks[_loc5_ / 50]);
               if(this.sprite.contains(_loc4_))
               {
                  this.stage.removeChild(_loc4_);
               }
               this.stage.addChild(_loc4_);
               _loc4_.width = 100;
               _loc4_.x = 17;
               _loc4_.y = _loc5_ - 8;
            }
            else
            {
               _loc3_ = 10;
            }
            this.sprite.graphics.beginFill(0);
            this.sprite.graphics.drawRect(0,_loc5_,_loc3_,1);
            this.sprite.graphics.beginFill(16777215);
            this.sprite.graphics.drawRect(1,_loc5_ + 1,_loc3_,1);
            if(_loc5_ < param2 - 5)
            {
               this.sprite.graphics.beginFill(0);
               this.sprite.graphics.drawRect(param1 - _loc3_,_loc5_,_loc3_,1);
            }
            _loc5_ += 5;
         }
         this.sprite.graphics.endFill();
      }
      
      private function onRightClick(param1:MouseEvent) : void
      {
         this.cm.display(this.stage,param1.stageX,param1.stageY);
      }
      
      private function onFullScreen(param1:FullScreenEvent) : void
      {
         this.fullScreenMenuItem.label = param1.fullScreen ? "Full Screen Off" : "Full Screen";
      }
      
      private function onKeyDown(param1:KeyboardEvent) : void
      {
         var _loc2_:uint = param1.shiftKey ? 5 : 1;
         switch(param1.keyCode)
         {
            case Keyboard.DOWN:
               if(param1.ctrlKey)
               {
                  this.height += _loc2_;
               }
               else
               {
                  this.y += _loc2_;
               }
               break;
            case Keyboard.UP:
               if(param1.ctrlKey)
               {
                  this.height -= _loc2_;
               }
               else
               {
                  this.y -= _loc2_;
               }
               break;
            case Keyboard.RIGHT:
               if(param1.ctrlKey)
               {
                  this.width += _loc2_;
               }
               else
               {
                  this.x += _loc2_;
               }
               break;
            case Keyboard.LEFT:
               if(param1.ctrlKey)
               {
                  this.width -= _loc2_;
               }
               else
               {
                  this.x -= _loc2_;
               }
               break;
            case 78:
               if(param1.ctrlKey)
               {
                  this.createNewRuler();
               }
         }
      }
      
      private function onMouseDown(param1:Event) : void
      {
         if(stage.mouseX >= 0 && stage.mouseX <= GRIPPER_SIZE && stage.mouseY >= 0 && stage.mouseY <= GRIPPER_SIZE)
         {
            startResize(NativeWindowResize.TOP_LEFT);
         }
         else if(stage.mouseX <= this.width && stage.mouseX >= this.width - GRIPPER_SIZE && stage.mouseY >= 0 && stage.mouseY <= GRIPPER_SIZE)
         {
            startResize(NativeWindowResize.TOP_RIGHT);
         }
         else if(stage.mouseX >= 0 && stage.mouseX <= GRIPPER_SIZE && stage.mouseY <= this.height && stage.mouseY >= this.height - GRIPPER_SIZE)
         {
            startResize(NativeWindowResize.BOTTOM_LEFT);
         }
         else if(stage.mouseX <= this.width && stage.mouseX >= this.width - GRIPPER_SIZE && stage.mouseY <= this.height && stage.mouseY >= this.height - GRIPPER_SIZE)
         {
            startResize(NativeWindowResize.BOTTOM_RIGHT);
         }
         else if(stage.mouseX >= 0 && stage.mouseX <= GRIPPER_SIZE)
         {
            startResize(NativeWindowResize.LEFT);
         }
         else if(stage.mouseX >= this.width - GRIPPER_SIZE && stage.mouseX <= this.width)
         {
            startResize(NativeWindowResize.RIGHT);
         }
         else if(stage.mouseY >= 0 && stage.mouseY <= GRIPPER_SIZE)
         {
            startResize(NativeWindowResize.TOP);
         }
         else if(stage.mouseY >= this.height - GRIPPER_SIZE && stage.mouseY <= this.height)
         {
            startResize(NativeWindowResize.BOTTOM);
         }
         else
         {
            startMove();
         }
      }
      
      private function onWindowResize(param1:NativeWindowBoundsEvent) : void
      {
         this.drawTicks(param1.afterBounds.width,param1.afterBounds.height);
         this.updateDimensions(param1.afterBounds.width,param1.afterBounds.height);
      }
      
      private function onExitMenuItem(param1:Event) : void
      {
         NativeApplication.nativeApplication.exit();
      }
      
      private function onFullScreenMenuItem(param1:Event) : void
      {
         stage.displayState = stage.displayState == StageDisplayState.NORMAL ? StageDisplayState.FULL_SCREEN : StageDisplayState.NORMAL;
      }
      
      private function resizeTo(param1:Event) : void
      {
         switch(param1.target)
         {
            case this.preset800x600MenuItem:
               this.bounds = new Rectangle(this.x,this.y,800,600);
               break;
            case this.preset1024x768MenuItem:
               this.bounds = new Rectangle(this.x,this.y,1024,768);
               break;
            case this.preset1280x800MenuItem:
               this.bounds = new Rectangle(this.x,this.y,1280,800);
         }
      }
      
      private function onDoubleClick(param1:Event) : void
      {
         this.onClosing(param1);
         close();
      }
      
      private function createNewRuler() : void
      {
         var _loc1_:Ruler = new Ruler(width,height,x + 20,y + 20,this.sprite.alpha);
      }
      
      private function onClosing(param1:Event) : void
      {
         this.closeTooltip();
      }
      
      private function onNewRulerMenuItem(param1:Event) : void
      {
         this.createNewRuler();
      }
      
      private function closeTooltip() : void
      {
         if(this.tooltip != null)
         {
            this.tooltip.close();
            this.tooltip = null;
         }
      }
      
      private function onHelpMenuItem(param1:Event) : void
      {
         new HelpWindow().activate();
      }
      
      private function onCopy(param1:Event) : void
      {
         var _loc2_:String = null;
         var _loc3_:String = this.dimensions.text;
         switch(param1.target)
         {
            case this.copyWidthMenuItem:
               _loc2_ = _loc3_.substring(0,_loc3_.indexOf("x") - 1);
               break;
            case this.copyHeightMenuItem:
               _loc2_ = _loc3_.substring(_loc3_.indexOf("x") + 2,_loc3_.length);
         }
         Clipboard.generalClipboard.setData(ClipboardFormats.TEXT_FORMAT,_loc2_);
      }
      
      private function onMouseWheel(param1:MouseEvent) : void
      {
         var _loc2_:int = param1.delta < 0 ? -1 : 1;
         if(this.sprite.alpha >= 0.1 || param1.delta > 0)
         {
            this.sprite.alpha += _loc2_ / 50;
         }
      }
      
      private function updateDimensions(param1:int, param2:int) : void
      {
         if(param1 < 70 || param2 < 30)
         {
            if(this.tooltip == null)
            {
               this.dimensions.visible = false;
               this.tooltip = new Tooltip();
            }
         }
         else
         {
            this.dimensions.visible = true;
            if(this.tooltip != null)
            {
               this.closeTooltip();
            }
         }
         this.dimensions.x = param1 / 2 - this.dimensions.width / 2;
         this.dimensions.y = param2 / 2 - this.dimensions.height / 2;
         var _loc3_:String = param1 + " x " + param2;
         this.dimensions.text = _loc3_;
         if(this.tooltip != null)
         {
            this.tooltip.text = _loc3_;
         }
      }
   }
}

